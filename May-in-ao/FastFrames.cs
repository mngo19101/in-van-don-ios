using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;

namespace A7Preview {
    // Reassemble by job and index. A BLE event can reach the async handler out of order.
    sealed class FastFrames {
        const int MaxRaw=174080, MaxPayload=MaxRaw+4096+36;
        byte[][] parts;
        int bytes;
        public uint Id { get; private set; }
        public int Count { get; private set; }
        public int Total { get { return parts==null ? 0 : parts.Length; } }
        public bool Complete { get { return Count!=0 && Count==Total; } }
        public void Reset() { Id=0; parts=null; bytes=Count=0; }
        public bool Add(byte[] packet) {
            if(packet.Length<9 || packet.Length>512) throw new InvalidDataException("Độ dài gói in không hợp lệ.");
            uint id=BitConverter.ToUInt32(packet,0);
            int index=BitConverter.ToUInt16(packet,4), total=BitConverter.ToUInt16(packet,6);
            if(id==0 || total>15000 || index>=total) throw new InvalidDataException("Sai chỉ số gói in.");
            if(parts==null) { Id=id; parts=new byte[total][]; }
            if(id!=Id || total!=Total || parts[index]!=null || bytes+packet.Length-8>MaxPayload)
                throw new InvalidDataException("Gói in bị trùng hoặc không khớp.");
            parts[index]=packet;
            Count++; bytes+=packet.Length-8;
            return index==Total-1;
        }
        public byte[] Finish() {
            if(!Complete || bytes<=36) throw new InvalidDataException("Chưa nhận đủ dữ liệu tem.");
            var payload=new byte[bytes];
            int cursor=0;
            foreach(var p in parts) {
                Buffer.BlockCopy(p,8,payload,cursor,p.Length-8);
                cursor+=p.Length-8;
            }
            int size=BitConverter.ToInt32(payload,0);
            if(size<=0 || size>MaxRaw) throw new InvalidDataException("Sai kích thước tem.");
            var raw=new byte[size];
            using(var zip=new DeflateStream(new MemoryStream(payload,36,bytes-36,false),CompressionMode.Decompress)) {
                int used=0,n;
                while(used<size && (n=zip.Read(raw,used,size-used))>0) used+=n;
                if(used!=size || zip.ReadByte()!=-1) throw new InvalidDataException("Sai kích thước sau giải nén.");
            }
            using(var sha=SHA256.Create()) {
                if(!sha.ComputeHash(raw).SequenceEqual(payload.Skip(4).Take(32)))
                    throw new InvalidDataException("Dữ liệu tem bị lỗi. Hãy gửi lại.");
            }
            return raw;
        }
        public static LabelPage Page(byte[] raw) {
            var decoder=new Decoder();
            LabelPage result=null;
            try {
                for(int pos=0;pos<raw.Length;pos+=512) {
                    var chunk=new byte[Math.Min(512,raw.Length-pos)];
                    Buffer.BlockCopy(raw,pos,chunk,0,chunk.Length);
                    decoder.Feed(chunk,delegate(LabelPage p) {
                        if(result!=null) {p.Dispose();throw new InvalidDataException("Nhận nhiều tem trong một lệnh.");}
                        result=p;
                    });
                }
                if(result==null || decoder.Count!=0) throw new InvalidDataException("Lệnh tem không đầy đủ.");
                return result;
            } catch { if(result!=null) result.Dispose(); throw; }
        }
        static void Reject(Action run) {
            try { run(); } catch(InvalidDataException) { return; }
            throw new Exception("Malformed job accepted");
        }
        public static void Check(string source,string folder) {
            var packets=File.ReadAllLines(Path.Combine(source,"A7-fast.txt")).Select(Convert.FromBase64String).ToArray();
            var reference=File.ReadAllBytes(Path.Combine(source,"A7-report.bin"));
            var frames=new FastFrames();
            foreach(var packet in packets.Reverse()) frames.Add(packet);
            var raw=frames.Finish();
            if(!raw.SequenceEqual(reference)) throw new Exception("Lossy job");
            using(var label=Page(raw)) {
                label.Preview.Save(Path.Combine(folder,"A7-fast.png"),System.Drawing.Imaging.ImageFormat.Png);
            }
            frames.Reset();
            foreach(var packet in packets.Skip(1)) frames.Add(packet);
            Reject(delegate{frames.Finish();});
            frames.Add(packets[0]);
            Reject(delegate{frames.Add(packets[0]);});
            frames.Reset();
            packets[0][12]^=1;
            foreach(var packet in packets) frames.Add(packet);
            Reject(delegate{frames.Finish();});
            Reject(delegate{using(var p=Page(raw.Concat(raw).ToArray())){}});
            Reject(delegate{frames.Add(new byte[8]);});
            File.WriteAllText(Path.Combine(folder,"fast-checks.txt"),
                String.Format("PASS {0} packets / {1} wire bytes vs {2} packets / {3} raw bytes. Byte-identical TSPL, reverse order, missing, duplicate, corrupt checksum, malformed packet, double label.",
                packets.Length,packets.Sum(p=>p.Length),(raw.Length+179)/180,raw.Length));
        }
    }
}
