using System;
using System.Drawing;
using System.Windows.Forms;
using System.Runtime.InteropServices;

public class InstallerWindow : Form {
    [DllImport("shell32.dll",CharSet=CharSet.Unicode,ExactSpelling=true)]
    static extern int SetCurrentProcessExplicitAppUserModelID(string id);
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    public static void InitializeDisplay(bool summer) {
        SetProcessDPIAware();
        SetCurrentProcessExplicitAppUserModelID("Lavoris.QQ.RU."+(summer?"Summer":"FiveMemories"));
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
    }

    public readonly TextBox game=new TextBox(), workspace=new TextBox();
    public readonly Button install=new Button(),restore=new Button(),find=new Button(),browse=new Button(),
        refreshButton=new Button(),details=new Button(),diagnose=new Button(),logs=new Button();
    public readonly Label state=new Label(),hint=new Label();
    public readonly ProgressBar meter=new ProgressBar();
    public readonly CheckBox beta=new CheckBox();

    void Put(Control c,string text,int x,int y,int w,int h) {
        c.Text=text;
        c.SetBounds(x,y,w,h);
        var b=c as Button;
        if(b!=null){
            b.UseVisualStyleBackColor=false;
            b.BackColor=Color.FromArgb(245,248,252);
            b.FlatStyle=FlatStyle.Flat;
            b.FlatAppearance.BorderColor=Color.FromArgb(199,211,228);
            b.Cursor=Cursors.Hand;
        }
        var l=c as Label;
        if(l!=null){l.UseMnemonic=false;l.AutoEllipsis=true;}
        Controls.Add(c);
    }

    public InstallerWindow(bool summer,string exe) {
        SuspendLayout();
        AutoScaleDimensions=new SizeF(96,96);
        AutoScaleMode=AutoScaleMode.Dpi;
        Font=new Font("Segoe UI",10);
        BackColor=Color.White;
        ForeColor=Color.FromArgb(25,49,82);
        StartPosition=FormStartPosition.CenterScreen;
        FormBorderStyle=FormBorderStyle.FixedSingle;
        MaximizeBox=false;
        ClientSize=new Size(716,504);
        Text=(summer?"QQ Summer":"QQ Five Memories")+" • Русский перевод";
        Icon=System.Drawing.Icon.ExtractAssociatedIcon(exe);
        var accent=summer?Color.FromArgb(184,36,55):Color.FromArgb(27,89,181);
        Put(new Panel{BackColor=accent},"",0,0,716,5);
        Put(new Label{Font=new Font(Font.FontFamily,18,FontStyle.Bold)},
            summer?"Memories of a Quintessential Summer":"Five Memories Spent With You",24,19,668,40);
        Put(new Label{ForeColor=Color.SlateGray},"Русский перевод    •    Steam    •    Сборка "+
            (summer?"13840879":"13840887")+"    •    Lavoris-Sec",27,62,662,26);
        game.ReadOnly=workspace.ReadOnly=true;
        game.BackColor=workspace.BackColor=Color.White;
        game.TabStop=workspace.TabStop=false;
        Put(new Label(),"Папка игры",27,100,660,23);
        Put(game,"",28,126,518,28);
        Put(find,"Обзор...",558,122,130,33);
        Put(new Label(),summer?"Рабочая папка для сборки и резерва оригиналов":"Рабочая папка для временных файлов сборки",27,169,662,23);
        Put(workspace,"",28,195,518,28);
        Put(browse,"Изменить",558,191,130,33);
        Put(new Panel{BackColor=Color.FromArgb(224,231,240)},"",28,242,660,1);
        state.Font=new Font(Font,FontStyle.Bold);
        Put(state,"",26,257,664,26);
        hint.ForeColor=Color.FromArgb(68,88,116);
        Put(hint,"Перед установкой закройте игру.",26,285,664,46);
        Put(beta,"Канал Beta",28,335,132,36);
        Put(refreshButton,"Проверить обновления",169,335,211,36);
        Put(details,"Что изменилось?",390,335,169,36);
        Put(logs,"Журналы",569,335,119,36);
        Put(meter,"",28,393,660,7);
        meter.Style=ProgressBarStyle.Marquee;
        meter.Visible=false;
        Put(install,"Установить перевод",28,423,246,50);
        Put(diagnose,"Test • Диагностика",285,423,189,50);
        Put(restore,"Вернуть оригиналы",485,423,203,50);
        install.Font=new Font(Font,FontStyle.Bold);
        install.BackColor=install.FlatAppearance.BorderColor=accent;
        install.ForeColor=Color.White;
        install.FlatAppearance.MouseOverBackColor=ControlPaint.Dark(accent,0.12f);
        install.FlatAppearance.MouseDownBackColor=ControlPaint.Dark(accent,0.25f);
        ResumeLayout(true);
    }
    public void Working(bool active) {
        foreach(Control c in new Control[]{install,restore,find,browse,beta,details,refreshButton,diagnose,logs})
            c.Enabled=!active;
        meter.Visible=active;
    }
}
