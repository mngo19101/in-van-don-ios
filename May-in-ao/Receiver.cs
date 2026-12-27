using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Storage.Streams;

namespace A7Preview {
    sealed class Receiver : IDisposable {
        public static readonly Guid Service = new Guid("A7318001-842E-4F73-9D4B-24DE879A7100");
        public static readonly Guid Input = new Guid("A7318002-842E-4F73-9D4B-24DE879A7100");
        GattServiceProvider provider;
        GattLocalCharacteristic input;
        readonly Decoder decode = new Decoder();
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
            // Each iOS chunk is acknowledged before the next write to keep order intact.
            var options = new GattLocalCharacteristicParameters {
                CharacteristicProperties=GattCharacteristicProperties.Write,
                WriteProtectionLevel=GattProtectionLevel.Plain, UserDescription="A7 TSPL input"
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
                if(disposed || request.Offset!=0 || request.Value.Length>512) {
                    request.RespondWithProtocolError(0x0d);return;
                }
                byte[] bytes=new byte[(int)request.Value.Length];
                using(var r=DataReader.FromBuffer(request.Value)) {r.ReadBytes(bytes);}
                string device=args.Session.DeviceId.Id;
                lock(sync) {
                    var now=DateTime.UtcNow;
                    if(source!=device && decode.Count>0 && (now-last).TotalSeconds<15) {
                        request.RespondWithProtocolError(0x0e); return;
                    }
                    if(source!=device || (now-last).TotalSeconds>=15) decode.Reset();
                    source=device;
                    last=now;
                    Interlocked.Increment(ref Packets);
                    try {decode.Feed(bytes,Received);}
                    finally {Count=decode.Count;Total=decode.Total;}
                }
                if(request.Option==GattWriteOption.WriteWithResponse) request.Respond();
            } catch(Exception e) {
                try { if(request!=null) request.RespondWithProtocolError(0x0e); } catch {}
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
            lock(sync){decode.Reset();source=null;}
        }
    }
}
