using System;
using System.IO;
using System.Drawing;
using System.Drawing.Imaging;
using System.Windows.Forms;
using System.Threading;

namespace A7Preview {
    sealed class MainWindow : Form {
        static readonly Color Ink=Color.FromArgb(29,31,38);
        static readonly Color Muted=Color.FromArgb(90,96,109);
        static readonly Color Red=Color.FromArgb(193,16,45);
        static readonly Color Green=Color.FromArgb(12,120,76);
        static readonly Color Paper=Color.FromArgb(244,245,248);
        readonly Receiver ble=new Receiver();
        readonly ListBox history=new ListBox();
        readonly PictureBox image=new PictureBox();
        readonly Panel sidebar=new Panel(), deck=new Panel();
        readonly Label heading, state, stream, count, emptyTitle, emptyCopy, detail, tips;
        readonly Button save,clear;
        readonly System.Windows.Forms.Timer timer=new System.Windows.Forms.Timer();
        readonly DateTime opened=DateTime.UtcNow;
        readonly string statusFile=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"A7PreviewFast","status.txt");
        int serial;
        string lastStatus="", lastWrite="", problem="";
        DateTime lastError=DateTime.MinValue;
        bool closing,starting=true,waitingForLegacy;
        readonly bool artwork;
        [STAThread]
        static int Main(string[] args) {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            if(args.Length==3 && args[0]=="--check") {
                try {Decoder.Check(args[1],args[2]);FastFrames.Check(args[1],args[2]);return 0;}
                catch(Exception e){Directory.CreateDirectory(args[2]);File.WriteAllText(Path.Combine(args[2],"failure.txt"),e.ToString());return 2;}
            }
            bool preview=args.Length==2 && args[0]=="--layout";
            bool first;
            using(var mutex=new Mutex(true,preview ? @"Local\A7PreviewFastQA" : @"Local\A7PreviewFastBLE",out first)) {
                if(!first) return 0;
                Application.Run(new MainWindow(preview,preview ? args[1] : ""));
            }
            return 0;
        }
        static Label Txt(Control parent,string text,int x,int y,int w,int h,float size,Color color,bool bold) {
            var l=new Label{Text=text,AutoSize=false,ForeColor=color,BackColor=Color.Transparent,
                Font=new Font("Segoe UI",size,bold ? FontStyle.Bold:FontStyle.Regular,GraphicsUnit.Pixel),
                TextAlign=ContentAlignment.MiddleLeft,UseMnemonic=false};
            l.SetBounds(x,y,w,h);parent.Controls.Add(l);return l;
        }
        static Button Btn(Control parent,string text,int x,int y,int w,Color bg,Color fg) {
            var b=new Button{Text=text,FlatStyle=FlatStyle.Flat,BackColor=bg,ForeColor=fg,Cursor=Cursors.Hand,
                Font=new Font("Segoe UI",14,FontStyle.Bold,GraphicsUnit.Pixel)};
            b.FlatAppearance.BorderSize=0;
            b.SetBounds(x,y,w,40);parent.Controls.Add(b);return b;
        }
        public MainWindow(bool preview,string layoutPath) {
            artwork=preview;
            Text="Máy in ảo A7 · Nhanh  |  In vận đơn";
            StartPosition=FormStartPosition.CenterScreen;
            AutoScaleMode=AutoScaleMode.None;
            BackColor=Paper; ClientSize=new Size(860,620);
            MinimumSize=new Size(798,600);
            Font=new Font("Segoe UI",14,FontStyle.Regular,GraphicsUnit.Pixel);
            DoubleBuffered=true;
            sidebar.SetBounds(0,0,335,620);
            sidebar.Anchor=AnchorStyles.Top|AnchorStyles.Left|AnchorStyles.Bottom;
            sidebar.BackColor=Color.White;Controls.Add(sidebar);
            deck.SetBounds(335,0,525,620);
            deck.Anchor=AnchorStyles.Top|AnchorStyles.Left|AnchorStyles.Right|AnchorStyles.Bottom;
            deck.BackColor=Paper;Controls.Add(deck);
            Txt(sidebar,"IN VẬN ĐƠN    /    BLUETOOTH LE",24,21,288,24,13,Red,true);
            heading=Txt(sidebar,"Máy in ảo A7 · Nhanh",23,48,290,48,26,Ink,true);
            state=Txt(sidebar,"Đang mở Bluetooth…",25,97,289,29,16,Muted,true);
            Txt(sidebar,"Tên máy tính    "+Environment.MachineName,25,128,289,25,14,Muted,false);
            var instructions=new Panel{BackColor=Paper};
            instructions.SetBounds(24,171,287,146);sidebar.Controls.Add(instructions);
            Txt(instructions,"Trên iPhone  ·  Bản 1.0.5",13,9,261,27,15,Ink,true);
            Txt(instructions,"1.  Chạm In thử qua Bluetooth.\n2.  Chọn Máy in ảo A7 · Nhanh.\n3.  Bấm In thử 1 tem.",13,36,266,75,15,Ink,false);
            Txt(instructions,"Chưa thấy? Chọn Tìm máy in ảo trên PC.",13,110,268,26,13,Muted,false);
            count=Txt(sidebar,"Tem đã nhận  ·  0",24,330,288,31,16,Ink,true);
            history.SetBounds(24,369,287,132);
            history.BackColor=Paper;history.ForeColor=Ink;history.BorderStyle=BorderStyle.None;
            history.DrawMode=DrawMode.OwnerDrawFixed;history.ItemHeight=32;history.IntegralHeight=false;
            history.DrawItem+=DrawRow;
            history.Anchor=AnchorStyles.Top|AnchorStyles.Left|AnchorStyles.Bottom;
            history.SelectedIndexChanged+=delegate{Display();};
            sidebar.Controls.Add(history);
            clear=Btn(sidebar,"Xóa tem",24,522,116,Paper,Red);
            clear.Enabled=false;
            clear.Click+=delegate{ClearHistory();};
            var quit=Btn(sidebar,"Tắt máy in ảo",150,522,161,Ink,Color.White);
            quit.Click+=delegate{Close();};
            clear.Anchor=quit.Anchor=AnchorStyles.Left|AnchorStyles.Bottom;
            tips=Txt(sidebar,"Tự tắt sau 2 giờ không nhận dữ liệu.",24,571,300,26,13,Muted,false);
            tips.Anchor=AnchorStyles.Left|AnchorStyles.Bottom;
            detail=Txt(deck,"Xem trước tem A7",24,18,350,40,18,Ink,true);
            save=Btn(deck,"Lưu PNG",390,18,110,Color.White,Red);
            save.Anchor=AnchorStyles.Top|AnchorStyles.Right;
            save.Enabled=false;save.Click+=delegate{Save();};
            image.SetBounds(28,74,469,466);
            image.SizeMode=PictureBoxSizeMode.Zoom;image.BackColor=Paper;
            image.Anchor=AnchorStyles.Top|AnchorStyles.Bottom|AnchorStyles.Left|AnchorStyles.Right;
            deck.Controls.Add(image);
            emptyTitle=Txt(image,"Đang chờ tem đầu tiên",12,193,445,39,23,Ink,true);
            emptyCopy=Txt(image,"Tem gửi qua Bluetooth sẽ hiện ở đây.\nKhông cần giấy hoặc mực in.",12,237,445,58,15,Muted,false);
            emptyTitle.TextAlign=emptyCopy.TextAlign=ContentAlignment.MiddleCenter;
            emptyTitle.Anchor=emptyCopy.Anchor=AnchorStyles.Left|AnchorStyles.Right;
            stream=Txt(deck,"Chưa nhận dữ liệu",16,555,493,51,14,Muted,false);
            stream.TextAlign=ContentAlignment.MiddleCenter;
            stream.Anchor=AnchorStyles.Left|AnchorStyles.Right|AnchorStyles.Bottom;
            ble.Status=delegate(string s){Post(delegate{Change(s);});};
            ble.Received=delegate(LabelPage page){if(!Post(delegate{Add(page);}))page.Dispose();};
            ble.Error=delegate(string error){Post(delegate{problem=error;lastError=DateTime.UtcNow;});};
            timer.Interval=250;
            timer.Tick+=delegate{UpdateStatus();};
            Shown+=async delegate{
                if(artwork){
                    Change("Started");
                    using(var shot=new Bitmap(Width,Height)){DrawToBitmap(shot,new Rectangle(0,0,Width,Height));shot.Save(layoutPath,ImageFormat.Png);}
                    Close();return;
                }
                timer.Start();
                try {
                    if(LegacyOpen()) {
                        waitingForLegacy=true;
                        state.Text="●  Chờ tắt máy in ảo cũ";
                        emptyTitle.Text="Máy in ảo cũ đang mở";
                        emptyCopy.Text="Lưu các tem cần giữ rồi tắt cửa sổ bản cũ.\nBản Nhanh sẽ tự bật Bluetooth.";
                        WriteStatus("WaitingForLegacy");
                        while(!closing && LegacyOpen()) await System.Threading.Tasks.Task.Delay(750);
                        if(closing) return;
                        waitingForLegacy=false;
                        emptyTitle.Text="Đang chờ tem đầu tiên";
                        emptyCopy.Text="Tem gửi qua Bluetooth sẽ hiện ở đây.\nKhông cần giấy hoặc mực in.";
                        state.Text="Đang mở Bluetooth…";
                        await System.Threading.Tasks.Task.Delay(850);
                    }
                    if(!closing) await ble.Start();
                } catch(Exception ex) {Change("Error");problem=ex.Message;lastError=DateTime.UtcNow;}
                finally {starting=false;UpdateStatus();}
            };
            FormClosed+=delegate{
                closing=true;timer.Stop();ble.Dispose();ClearHistory();
                if(!artwork)WriteStatus("Stopped");
            };
        }
        static bool LegacyOpen() {
            Mutex legacy;
            if(!Mutex.TryOpenExisting(@"Local\A7PreviewBLE",out legacy)) return false;
            legacy.Dispose();
            return true;
        }
        void DrawRow(object sender,DrawItemEventArgs e) {
            if(e.Index<0 || e.Index>=history.Items.Count)return;
            bool active=(e.State&DrawItemState.Selected)!=0;
            using(var brush=new SolidBrush(active?Color.FromArgb(253,232,236):Paper))e.Graphics.FillRectangle(brush,e.Bounds);
            var r=e.Bounds; r.X+=10;
            TextRenderer.DrawText(e.Graphics,history.Items[e.Index].ToString(),Font,r,active?Red:Ink,
                TextFormatFlags.VerticalCenter|TextFormatFlags.Left);
        }
        bool Post(Action a) {
            if(closing || IsDisposed || !IsHandleCreated)return false;
            try {BeginInvoke(a);return true;}catch(InvalidOperationException){return false;}
        }
        void Change(string status) {
            lastStatus=status;
            bool on=status.StartsWith("Started");
            state.ForeColor=on ? Green:Red;
            state.Text=on ? "●  Đang phát Bluetooth" : "●  Chưa phát Bluetooth";
            if(!on && !starting)stream.Text="Kiểm tra Bluetooth và mở lại máy in ảo.";
            WriteStatus(status);
        }
        void WriteStatus(string status) {
            if(artwork)return;
            string s=String.Format("Status={0}\r\nProcess={1}\r\nPackets={2}\r\nLabels={3}\r\nPacketsPending={4}\r\n",
                status,System.Diagnostics.Process.GetCurrentProcess().Id,Interlocked.Read(ref ble.Packets),serial,ble.Count);
            if(s==lastWrite)return;
            try {
                Directory.CreateDirectory(Path.GetDirectoryName(statusFile)); File.WriteAllText(statusFile,s);
                lastWrite=s;
            } catch(IOException) {}catch(UnauthorizedAccessException){}
        }
        void UpdateStatus() {
            if(closing)return;
            var last=ble.LastActivity;
            if(last<opened)last=opened;
            var idle=DateTime.UtcNow-last;
            if(idle.TotalHours>=2){ Close();return; }
            if(waitingForLegacy){stream.Text="Đang chờ bản cũ nhả kết nối Bluetooth.";return;}
            var wasActive=lastStatus.StartsWith("Started");
            if(!starting && wasActive!=ble.Active) Change(ble.Active?"Started":"Offline");
            if((DateTime.UtcNow-lastError).TotalSeconds<12)stream.Text=problem;
            else if(!ble.Active)stream.Text=starting ? "Đang khởi động…" : "Kiểm tra Bluetooth và mở lại máy in ảo.";
            else if(ble.Count!=0)stream.Text=idle.TotalSeconds>15 ? "Tem chưa đủ dữ liệu. Hãy kết nối và gửi lại." :
                String.Format("Đang nhận tem   ·   {0:N0} / {1:N0} gói",ble.Count,ble.Total);
            else stream.Text=history.Items.Count==0 ? "Đã sẵn sàng nhận tem qua Bluetooth" : "Đã nhận đủ dữ liệu   ·   Chọn một tem để xem lại";
            WriteStatus(lastStatus);
        }
        void Add(LabelPage page) {
            if(closing){page.Dispose();return;}
            lastError=DateTime.MinValue;
            page.Index=++serial;
            history.Items.Insert(0,page);
            if(history.Items.Count>12) {
                var old=(LabelPage)history.Items[12];history.Items.RemoveAt(12);old.Dispose();
            }
            history.SelectedIndex=0;history.TopIndex=0;Display();
        }
        void Display(){
            var p=history.SelectedItem as LabelPage;
            clear.Enabled=history.Items.Count>0;
            save.Enabled=p!=null;
            count.Text="Tem đã nhận  ·  "+history.Items.Count;
            image.Image=p==null?null:p.Preview;
            emptyTitle.Visible=emptyCopy.Visible=p==null;
            detail.Text=p==null?"Xem trước tem A7":String.Format("Tem {0:00}  ·  {1} × {2} mm  ·  {3} dpi",p.Index,p.WidthMM,p.HeightMM,p.Dpi);
        }
        void ClearHistory() {
            image.Image=null;
            foreach(LabelPage p in history.Items)p.Dispose();
            history.Items.Clear();Display();
        }
        void Save() {
            var p=history.SelectedItem as LabelPage;
            if(p==null)return;
            using(var clone=new Bitmap(p.Preview))
            using(var picker=new SaveFileDialog{FileName="Tem-A7-"+p.Index+".png",Filter="Ảnh PNG|*.png"}) {
                clone.SetResolution(p.Dpi,p.Dpi);
                if(picker.ShowDialog(this)==DialogResult.OK) {
                    try {clone.Save(picker.FileName,ImageFormat.Png);}
                    catch(Exception) { MessageBox.Show("Không lưu được ảnh. Vui lòng chọn thư mục khác."); }
                }
            }
        }
    }
}
