from pathlib import Path
import struct,plistlib,zipfile,hashlib,sys
path=Path(sys.argv[1])
archive=zipfile.ZipFile(path)
assert archive.testzip() is None
root='Payload/InVanDon.app/'
p=plistlib.loads(archive.read(root+'Info.plist'))
for k in ['CFBundleIdentifier','CFBundleShortVersionString','CFBundleVersion','CFBundleDisplayName','MinimumOSVersion','NSBluetoothAlwaysUsageDescription','CFBundleIcons','UIDeviceFamily','UIApplicationSceneManifest']:
 print(k,p.get(k))
assert p['CFBundleDisplayName']=='In vận đơn' and p['NSBluetoothAlwaysUsageDescription']
binary=archive.read(root+p['CFBundleExecutable'])
header=struct.unpack('<II',binary[:8])
assert header==(0xfeedfacf,0x100000c),header
print('Mach-O arm64 executable',len(binary),'bytes')
for file in Path('App/Web').rglob('*'):
 if file.is_file():
  a=archive.read(root+file.relative_to('App').as_posix())
  if file.suffix in ('.js','.html','.svg','.txt','.css','.json'):
   assert file.read_bytes().replace(b'\r\n',b'\n')==a.replace(b'\r\n',b'\n'), file
  else:
   assert file.read_bytes()==a, file
assert not any(f.endswith(('.env','.mobileprovision','.p12','.pem','.key','.db','.swift')) for f in archive.namelist())
print(len(archive.namelist()),'files. Local resources match. SHA-256',hashlib.sha256(path.read_bytes()).hexdigest())
