using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.IO;
using System.Collections.Generic;

namespace A7Preview {
    sealed class LabelPage : IDisposable {
        public readonly int WidthMM, HeightMM, Dpi, Left, Top, RowBytes, Rows;
        public readonly Bitmap Preview;
        public readonly DateTime Received = DateTime.Now;
        public int Index;
        public LabelPage(int width, int height, int scale, int x, int y, int stride, int rows, byte[] data, int offset) {
            WidthMM=width; HeightMM=height; Dpi=scale==8 ? 203:300;
            Left=x; Top=y; RowBytes=stride; Rows=rows;
            // The iOS TSPL stream packs eight pixels per byte, 0 = black, MSB first.
            using (var pixels=new Bitmap(stride*8,rows,PixelFormat.Format1bppIndexed)) {
                var palette=pixels.Palette;
                palette.Entries[0]=Color.Black; palette.Entries[1]=Color.White; pixels.Palette=palette;
                var bits=pixels.LockBits(new Rectangle(0,0,stride*8,rows),ImageLockMode.WriteOnly,PixelFormat.Format1bppIndexed);
                try {
                    for (int i=0;i<rows;i++) Marshal.Copy(data,offset+i*stride,IntPtr.Add(bits.Scan0,i*bits.Stride),stride);
                } finally {pixels.UnlockBits(bits);}
                Preview=new Bitmap(width*scale,height*scale,PixelFormat.Format24bppRgb);
                using (var g=Graphics.FromImage(Preview)) {
                    g.Clear(Color.White); g.DrawImageUnscaled(pixels,x,y);
                }
                Preview.SetResolution(Dpi,Dpi);
            }
        }
        public override string ToString() { return String.Format("Tem {0:00}     {1:HH:mm:ss}", Index, Received); }
        public void Dispose() { Preview.Dispose(); }
    }

    sealed class Decoder {
        const int Limit=174080;
        static readonly Regex Header = new Regex(
            @"\ASIZE (74|75|70) mm,(100|105) mm\r\nGAP 2 mm,0 mm\r\nDIRECTION 1\r\nREFERENCE 0,0\r\nCLS\r\nBITMAP (\d{1,2}),(\d{1,2}),(\d{1,3}),(\d{1,4}),0,",
            RegexOptions.CultureInvariant);
        static readonly byte[] Tail=Encoding.ASCII.GetBytes("\r\nPRINT 1,1\r\n");
        readonly byte[] buffer=new byte[Limit];
        int used, needed, start, w,h,left,top,stride,rows,scale;
        public int Count { get {return used;} }
        public int Total { get {return needed;} }
        public void Reset() {
            Array.Clear(buffer,0,used);
            used=needed=start=0;
        }
        static int Number(Match m,int index) { return int.Parse(m.Groups[index].Value); }
        void Fail() { Reset(); throw new InvalidDataException("Lệnh in bị thiếu hoặc không đúng định dạng TSPL của app A7."); }
        public void Feed(byte[] data, Action<LabelPage> accept) {
            if (data.Length<1 || data.Length>1024 || used+data.Length>Limit) Fail();
            Buffer.BlockCopy(data,0,buffer,used,data.Length);
            used+=data.Length;
            while (used>0) {
                if(start==0) {
                    var header=Header.Match(Encoding.ASCII.GetString(buffer,0,Math.Min(used,160)));
                    if(!header.Success) {
                        if(used>=160 || buffer[0]!=(byte)'S') Fail();
                        return;
                    }
                    start=header.Length;
                    w=Number(header,1);h=Number(header,2);left=Number(header,3);top=Number(header,4);
                    stride=Number(header,5);rows=Number(header,6);scale=top;
                    if((scale!=8 && scale!=12) || (w==74)!=(h==105) ||
                       stride!=((w-2)*scale)/8 || left!=(w*scale-stride*8)/2 || rows!=(h-2)*scale) Fail();
                    needed=start+stride*rows+Tail.Length;
                    if(needed>Limit) Fail();
                }
                if(used<needed) return;
                for(int j=0;j<Tail.Length;j++) if(buffer[needed-Tail.Length+j]!=Tail[j]) Fail();
                var page=new LabelPage(w,h,scale,left,top,stride,rows,buffer,start);
                int remain=used-needed;
                if(remain>0) Buffer.BlockCopy(buffer,needed,buffer,0,remain);
                Array.Clear(buffer,remain,used-remain);
                used=remain; needed=start=0;
                accept(page);
            }
        }

        public static void Check(string source,string folder) {
            Directory.CreateDirectory(folder);
            var files=Directory.GetFiles(source,"A7-*.bin");
            if(files.Length<1) throw new Exception("Missing simulator samples");
            var stream=new List<byte>();
            foreach(var file in files) {
                var data=File.ReadAllBytes(file);
                stream.AddRange(data);
                foreach(int part in new[]{20,180,512}) {
                    var decoder=new Decoder(); int count=0;
                    for(int i=0;i<data.Length;i+=part) {
                        var chunk=new byte[Math.Min(part,data.Length-i)];
                        Buffer.BlockCopy(data,i,chunk,0,chunk.Length);
                        decoder.Feed(chunk,delegate(LabelPage p) {
                            using(p) {
                                count++;
                                if(part==180) p.Preview.Save(Path.Combine(folder,Path.GetFileNameWithoutExtension(file)+".png"),ImageFormat.Png);
                            }
                        });
                    }
                    if(count!=1 || decoder.Count!=0) throw new Exception("Fragmented stream");
                }
            }
            var multi=new Decoder();int pages=0;
            byte[] all=stream.ToArray();
            for(int i=0;i<all.Length;i+=173) {
                var chunk=new byte[Math.Min(173,all.Length-i)];
                Buffer.BlockCopy(all,i,chunk,0,chunk.Length);
                multi.Feed(chunk,delegate(LabelPage p) { pages++;p.Dispose(); });
            }
            if(pages!=files.Length) throw new Exception("Batch count");
            try {
                multi.Feed(Encoding.ASCII.GetBytes("INVALID"),delegate(LabelPage p){ p.Dispose(); });
                throw new Exception("Invalid data accepted");
            } catch(InvalidDataException) {}
            File.WriteAllText(Path.Combine(folder,"checks.txt"),"PASS "+files.Length+" samples x 3 chunk sizes; batch="+pages+"; rejects malformed input.");
        }
    }
}
