from pathlib import Path
from zipfile import ZipFile
import shutil,subprocess,os
stage=Path('pack/stage')
sdk=Path(shutil.which('flutter.bat')).parent/'cache/artifacts/engine'
arch={'android-arm64':'arm64-v8a','android-x64':'x86_64','android-arm':'armeabi-v7a'}
with ZipFile(stage/'engine.jar','w') as jar:
 for platform,abi in arch.items():
  d=stage/'lib'/abi
  d.mkdir(parents=True,exist_ok=True)
  with ZipFile(sdk/(platform+'-release')/'flutter.jar') as engine:
   if platform=='android-arm64':
    for name in engine.namelist():
     if name.endswith('.class'): jar.writestr(name,engine.read(name))
   (stage/'full.so').write_bytes(engine.read('lib/'+abi+'/libflutter.so'))
   subprocess.run([os.environ.get('ZIG','zig'),'objcopy','--strip-all',stage/'full.so',d/'libflutter.so'],check=True)
  shutil.copyfile(Path('out',abi,'app.so'),d/'libapp.so')
shutil.copytree('out/flutter_assets',stage/'assets/flutter_assets',dirs_exist_ok=True)
