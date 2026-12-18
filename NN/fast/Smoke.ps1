$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot/../.."
try {
& NN/build/python-gpu/python.exe NN/fast/smoke.py
if ($LASTEXITCODE) { throw "Fixture generation failed" }
node tools/DrawPhoto/test.mjs
if ($LASTEXITCODE) { throw "Photo preparation tests failed" }
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class RunLua {
 const string D=@"C:\Program Files\vc\lua5.1.dll";
 [DllImport(D)] static extern IntPtr luaL_newstate();
 [DllImport(D)] static extern void luaL_openlibs(IntPtr l);
 [DllImport(D)] static extern int luaL_loadfile(IntPtr l,string path);
 [DllImport(D)] static extern int lua_pcall(IntPtr l,int n,int r,int e);
 [DllImport(D)] static extern IntPtr lua_tolstring(IntPtr l,int i,IntPtr n);
 [DllImport(D)] static extern void lua_close(IntPtr l);
 public static string Run(string path) {
 var l=luaL_newstate();
 try {
 luaL_openlibs(l);
 int status=luaL_loadfile(l,path);
 if(status==0) status=lua_pcall(l,0,1,0);
 var output=Marshal.PtrToStringUTF8(lua_tolstring(l,-1,IntPtr.Zero));
 if(status!=0) throw new Exception(output);
 return output;
 }finally{lua_close(l);}
 }
}
"@
[RunLua]::Run((Resolve-Path NN/warcraft/TestPixelArtScore.lua).Path)
[RunLua]::Run((Resolve-Path NN/warcraft/TestPhotoCompare.lua).Path)
[RunLua]::Run((Resolve-Path NN/warcraft/TestCreative.lua).Path)
[RunLua]::Run((Resolve-Path NN/fast/test.lua).Path)
[RunLua]::Run((Resolve-Path NN/warcraft/TestVote.lua).Path)
[RunLua]::Run((Resolve-Path NN/warcraft/TestColorPalette.lua).Path)
[RunLua]::Run((Resolve-Path NN/warcraft/TestRestart.lua).Path)
[RunLua]::Run((Resolve-Path NN/warcraft/TestLocale.lua).Path)
} finally { Pop-Location }

