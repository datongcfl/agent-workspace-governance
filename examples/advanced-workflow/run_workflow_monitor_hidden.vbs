Option Explicit

Dim shell, fso, scriptDir, ps1, psExe, cmd, exitCode

Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
ps1 = fso.BuildPath(scriptDir, "workflow_monitor_runner.ps1")
psExe = "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"

cmd = Chr(34) & psExe & Chr(34) & " -NoProfile -ExecutionPolicy Bypass -File " & Chr(34) & ps1 & Chr(34)
exitCode = shell.Run(cmd, 0, True)

WScript.Quit exitCode
