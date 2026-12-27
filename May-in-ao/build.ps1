$ErrorActionPreference='Stop'
$fx=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$metadata = Get-ChildItem -Path 'C:\Program Files (x86)\Windows Kits\10\UnionMetadata\10.*\Windows.winmd' | Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
$here=$PSScriptRoot
if (!$metadata) {throw 'Windows SDK not found.'}
$out=Join-Path $here 'May-in-ao-A7-Nhanh.exe'
& "$fx\csc.exe" /nologo /target:winexe /platform:x64 /optimize+ /out:$out /r:$metadata /r:System.Runtime.WindowsRuntime.dll /r:System.Runtime.dll /r:System.Runtime.InteropServices.WindowsRuntime.dll /r:System.Threading.Tasks.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Core.dll (Join-Path $here 'FastFrames.cs') (Join-Path $here 'Decoder.cs') (Join-Path $here 'Receiver.cs') (Join-Path $here 'View.cs')
if($LASTEXITCODE -ne 0){throw 'Build failed.'}
Get-Item -LiteralPath $out | Select-Object Name,Length
