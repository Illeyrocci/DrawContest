Set shell = CreateObject("WScript.Shell")
scriptDir = Replace(WScript.ScriptFullName, WScript.ScriptName, "")
shell.Run "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File """ & scriptDir & "draw-sample.ps1""", 0, False
