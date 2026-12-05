param([Parameter(Mandatory = $true)][string] $Path)
$ErrorActionPreference = 'Stop'
# Read-only Windows Restart Manager query. Never closes apps or releases locks.
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
public static class AquaSenseFileLocks {
  [StructLayout(LayoutKind.Sequential)] public struct ProcessIdentity {
    public int ProcessId; public System.Runtime.InteropServices.ComTypes.FILETIME Started;
  }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct Info {
    public ProcessIdentity Process;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string AppName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string ServiceName;
    public uint Type; public uint Status; public uint Session;
    [MarshalAs(UnmanagedType.Bool)] public bool Restartable;
  }
  [DllImport("rstrtmgr.dll", CharSet=CharSet.Unicode)] static extern int RmStartSession(out uint handle, int flags, StringBuilder key);
  [DllImport("rstrtmgr.dll", CharSet=CharSet.Unicode)] static extern int RmRegisterResources(uint handle, uint files, string[] paths, uint apps, ProcessIdentity[] processes, uint services, string[] names);
  [DllImport("rstrtmgr.dll")] static extern int RmGetList(uint handle, out uint needed, ref uint count, [In, Out] Info[] info, ref uint reasons);
  [DllImport("rstrtmgr.dll")] static extern int RmEndSession(uint handle);
  public static Info[] Find(string path) {
    uint handle;
    if (RmStartSession(out handle, 0, new StringBuilder(33)) != 0) throw new Exception("Could not start lock query.");
    try {
      if (RmRegisterResources(handle, 1, new string[] {path}, 0, null, 0, null) != 0) throw new Exception("Could not register lock query.");
      uint needed, count=0, reasons=0;
      int result=RmGetList(handle, out needed, ref count, null, ref reasons);
      if (result == 0) return new Info[0];
      if (result != 234) throw new Exception("Lock query failed: " + result);
      var items=new Info[needed]; count=needed;
      result=RmGetList(handle, out needed, ref count, items, ref reasons);
      if (result != 0) throw new Exception("Lock query changed: " + result);
      Array.Resize(ref items, (int)count); return items;
    } finally { RmEndSession(handle); }
  }
}
'@
$resolved = (Resolve-Path -LiteralPath $Path).Path
[AquaSenseFileLocks]::Find($resolved) | ForEach-Object {
  [pscustomobject]@{ ProcessId = $_.Process.ProcessId; Application = $_.AppName }
}
