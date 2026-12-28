Set objShell = CreateObject("WScript.Shell")
objShell.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""C:\HyperV\Scripts\HyperV-QuickDeploy.ps1""", 0, False
