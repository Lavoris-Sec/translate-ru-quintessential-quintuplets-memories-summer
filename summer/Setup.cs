using System;
using System.IO;
using System.IO.Compression;
using System.Diagnostics;
using System.Reflection;
using System.Security.Cryptography;
using System.Windows.Forms;
[assembly:AssemblyVersion("1.1.0.0")]
[assembly:AssemblyProduct("QQ Memories of a Quintessential Summer RU")]
class Summer {
    [STAThread] static int Main(string[] args) {
        string exe=Application.ExecutablePath;
        string folder=Path.Combine(Path.GetTempPath(),"QQ-Summer-"+Guid.NewGuid().ToString("N"));
        bool check=args.Length>0;
        try {
            if(check && (args.Length!=1 || (args[0]!="--check" && args[0]!="--check-beta" && args[0]!="--check-stable")))return 2;
            if(!File.Exists(exe+".sha256"))throw new Exception("Положите рядом с установщиком файл "+Path.GetFileName(exe)+".sha256");
            using(var h=SHA256.Create())
            using(var f=File.OpenRead(exe)){
                string digest=BitConverter.ToString(h.ComputeHash(f)).Replace("-","");
                if(!String.Equals(digest,File.ReadAllText(exe+".sha256").Trim().Split(' ')[0],StringComparison.OrdinalIgnoreCase))
                    throw new Exception("Не совпадает SHA-256. Скачайте оба файла из одного выпуска.");
            }
            Directory.CreateDirectory(folder);
            using(var stream=Assembly.GetExecutingAssembly().GetManifestResourceStream("summer"))
            using(var zip=new ZipArchive(stream,ZipArchiveMode.Read))zip.ExtractToDirectory(folder);
            foreach(string k in new[]{"powershell","freemote"})
                ZipFile.ExtractToDirectory(Path.Combine(folder,k+".zip"),Path.Combine(folder,k));
            var psi=new ProcessStartInfo(Path.Combine(folder,@"powershell\pwsh.exe"),
                "-NoProfile -NoLogo -STA -NonInteractive -File Menu.ps1"+(check?" -Mode "+args[0].Substring(2):""));
            psi.WorkingDirectory=folder;
            psi.EnvironmentVariables["QQ_SETUP_EXE"]=exe;
            psi.CreateNoWindow=true;
            psi.UseShellExecute=false;
            psi.RedirectStandardError=true;
            using(var p=Process.Start(psi)){
                string error=p.StandardError.ReadToEnd();
                p.WaitForExit();
                if(p.ExitCode!=0)throw new Exception(error.Length>0?error:"Не удалось открыть установщик.");
            }
            return 0;
        }catch(Exception e){
            if(check)File.WriteAllText(exe+".check.log",e.ToString());
            else MessageBox.Show(e.Message,"QQ Memories",MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        }finally{
            try{if(Directory.Exists(folder))Directory.Delete(folder,true);}catch(IOException){}catch(UnauthorizedAccessException){}
        }
    }
}
