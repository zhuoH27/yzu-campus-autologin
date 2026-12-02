' Run campus_login.ps1 in a truly hidden window (no console flash).
' Used by the scheduled task (see register_task.ps1) as its action.
' WshShell.Run window style 0 = hidden; wait=True so the exit code
' of powershell is propagated to the task scheduler via WScript.Quit.
Dim sh, fso, dir, ps, cmd, code
Set sh = CreateObject("Wscript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
ps = sh.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"
cmd = """" & ps & """ -NoProfile -NonInteractive -ExecutionPolicy Bypass -File """ & dir & "\campus_login.ps1"""
code = sh.Run(cmd, 0, True)
WScript.Quit code
