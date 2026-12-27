using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Storage.Streams;

namespace A7Preview {
    sealed class Receiver : IDisposable {
        public static readonly Guid Service = new Guid("A7318011-842E-4F73-9D4B-24DE879A7100");
        public static readonly Guid Input = new Guid("A7318012-842E-4F73-9D4B-24DE879A7100");
        GattServiceProvider provider;
        GattLocalCharacteristic input;
        readonly FastFrames frames = new FastFrames();
        readonly object sync = new object();
        string source;
        volatile bool disposed;
        DateTime last = DateTime.MinValue;
        public DateTime LastActivity { get { lock(sync) return last; } }
        public Action<string> Status;
        public Action<LabelPage> Received;
        public Action<string> Error;
        public int Total, Count;
        public long Packets;
        public bool Active {
            get {
                if (provider==null || disposed) return false;
                var s = provider.AdvertisementStatus.ToString();
                return s=="Started" || s=="StartedWithoutAllAdvertisementData";
            }
        }
        public async Task Start() {
            var adapter = await BluetoothAdapter.GetDefaultAsync();
            if (adapter==null || !adapter.IsPeripheralRoleSupported) throw new Exception("Bộ Bluetooth không hỗ trợ phát thiết bị BLE.");
            var created = await GattServiceProvider.CreateAsync(Service);
            if(created.Error!=BluetoothError.Success) throw new Exception("Không tạo được dịch vụ BLE. "+created.Error);
            if(disposed) return;
            provider=created.ServiceProvider;
            // Only acknowledge the final frame once a complete, verified label is ready.
            var options = new GattLocalCharacteristicParameters {
                CharacteristicProperties=GattCharacteristicProperties.Write | GattCharacteristicProperties.WriteWithoutResponse,
                WriteProtectionLevel=GattProtectionLevel.Plain, UserDescription="A7 Fast input"
            };
            var c = await provider.Service.CreateCharacteristicAsync(Input,options);
            if(c.Error!=BluetoothError.Success) throw new Exception("Không tạo được kênh in. "+c.Error);
            if(disposed) return;
            input=c.Characteristic;
            input.WriteRequested+=Write;
            provider.AdvertisementStatusChanged+=Change;
            provider.StartAdvertising(new GattServiceProviderAdvertisingParameters { IsConnectable=true, IsDiscoverable=true });
            await Task.Delay(800);
            if (!disposed) Status(provider.AdvertisementStatus.ToString());
        }
        void Change(GattServiceProvider service,GattServiceProviderAdvertisementStatusChangedEventArgs args) {
            if (!disposed) Status(args.Status.ToString());
        }
        async void Write(GattLocalCharacteristic sender,GattWriteRequestedEventArgs args) {
            var pending=args.GetDeferral();
            GattWriteRequest request=null;
            try {
                request=await args.GetRequestAsync();
                if(request==null) return;
                bool confirm=request.Option==GattWriteOption.WriteWithResponse;
                if(disposed || request.Offset!=0 || request.Value.Length>512)
                    throw new InvalidDataException("Gói dữ liệu không hợp lệ.");
                byte[] bytes=new byte[(int)request.Value.Length];
                using(var r=DataReader.FromBuffer(request.Value)) {r.ReadBytes(bytes);}
                string device=args.Session.DeviceId.Id;
                bool final;
                uint job;
                lock(sync) {
                    var now=DateTime.UtcNow;
                    if(disposed) throw new ObjectDisposedException("BLE");
                    if(source!=device && frames.Count>0 && (now-last).TotalSeconds<15)
                        throw new InvalidDataException("Đang nhận tem từ thiết bị khác.");
                    if(source!=device || (now-last).TotalSeconds>=15) frames.Reset();
                    source=device;
                    last=now;
                    Interlocked.Increment(ref Packets);
                    final=frames.Add(bytes);
                    job=frames.Id;
                    Count=frames.Count;Total=frames.Total;
                }
                if(final) {
                    try {
                        if(!confirm) throw new InvalidDataException("Thiếu yêu cầu xác nhận tem.");
                        for(int i=0;i<100;i++) {
                            lock(sync) {if(disposed || frames.Id!=job || frames.Complete) break;}
                            await Task.Delay(10);
                        }
                        lock(sync) {
                            if(disposed || source!=device || frames.Id!=job) throw new InvalidDataException("Đã ngắt kết nối.");
                            Received(FastFrames.Page(frames.Finish()));
                        }
                    } finally {
                        lock(sync) {
                            if(source==device && frames.Id==job) {frames.Reset(); Count=Total=0;}
                        }
                    }
                }
                if(confirm) request.Respond();
            } catch(Exception e) {
                try { if(request!=null && request.Option==GattWriteOption.WriteWithResponse) request.RespondWithProtocolError(0x0e); } catch {}
                if(!disposed) Error(e is InvalidDataException ? e.Message : "Kết nối bị gián đoạn. Thử ngắt rồi kết nối lại.");
            } finally { pending.Complete(); }
        }
        public void Dispose() {
            disposed=true;
            if(input!=null) input.WriteRequested-=Write;
            if(provider!=null) {
                provider.AdvertisementStatusChanged-=Change;
                try {provider.StopAdvertising();} catch {}
            }
            lock(sync){frames.Reset();source=null;}
        }
    }
}
