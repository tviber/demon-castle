import concurrent.futures as cf
import importlib.util
import json
import os
from pathlib import Path
import subprocess as sp
from tempfile import TemporaryDirectory
import threading

p=Path('scripts/publish-platform.py').resolve()
s=importlib.util.spec_from_file_location('lanes',p)
m=importlib.util.module_from_spec(s)
s.loader.exec_module(m)

with TemporaryDirectory() as temp:
 os.chdir(temp)
 sha='a'*40
 tag='v0.0.6'
 Path('docs/releases').mkdir(parents=True)
 Path(f'docs/releases/{tag}.md').write_text('notes')
 state={'ref':None,'release':False,'immutable':False,'draft':False,'body':'','fail_next_asset':False}
 assets={}
 lock=threading.Lock()
 publish_queue=threading.Lock()
 def gh(*args, **kwargs):
  with lock:
   def fail(): raise sp.CalledProcessError(1,args)
   if args[:2]==('api','repos/tviber/repo/git/refs'):
    if state['ref']:fail()
    state['ref']=args[-1].split('=',1)[1]
   elif args[0]=='api':
    if not state['ref']:fail()
    return sp.CompletedProcess(args,0,json.dumps({'sha':state['ref']}))
   elif args[1]=='view':
    if not state['release']:fail()
    return sp.CompletedProcess(args,0,json.dumps({'isDraft':state['draft'],'body':state['body']}))
   elif args[1]=='create':
    assert '--verify-tag' in args
    if state['release']:fail()
    assert '--draft' in args
    state.update(release=True,draft=True,body=Path(args[-1]).read_text())
   elif args[1]=='edit':
    assert args[3]=='--draft=false' and state['draft']
    assert any(a.startswith('SHA256SUMS.') for a in assets)
    assert any(a.startswith('BloodSummonHD-') for a in assets)
    state['draft']=False
   elif args[1]=='upload':
    assert '--clobber' not in args
    path=Path(args[-1])
    if state['fail_next_asset'] and path.name.startswith('BloodSummonHD-'):
     state['fail_next_asset']=False
     fail()
    if state['immutable'] or path.name in assets:fail()
    assets[path.name]=path.read_bytes()
   elif args[1]=='download':
    if args[-3] not in assets: fail()
    Path(args[-1],args[-3]).write_bytes(assets[args[-3]])
   else:raise AssertionError(args)
 m.gh=gh
 def lane(t, content='payload', commit=sha):
  r=Path(t,tag)
  r.mkdir(parents=True,exist_ok=True)
  a=r/f'BloodSummonHD-{tag}-{m.SUFFIX[t]}'
  a.write_text(content)
  (r/f'BUILD.{t}').write_text(commit+'\n')
  (r/f'SHA256SUMS.{t}').write_text(f'{m.sha256(a)}  ./{a.name}\n')
  with publish_queue:
   m.publish(r.parent,tag,t,commit,'tviber/repo')
 state['fail_next_asset']=True
 try: lane('windows')
 except sp.CalledProcessError: pass
 else: raise AssertionError('upload failure ignored')
 assert state['release'] and state['draft'] and set(assets)=={'SHA256SUMS.windows'}
 with cf.ThreadPoolExecutor(2) as pool:
  list(pool.map(lane,['windows','android']))
 assert not state['draft'] and len(assets)==4 and not any('macos' in a for a in assets)
 lane('android')
 assert len(assets)==4
 saved=assets.copy()
 try:lane('android','replaced')
 except ValueError as e:assert 'different' in str(e)
 else:raise AssertionError('replaced')
 assert assets==saved
 try:lane('macos',commit='b'*40)
 except ValueError as e:assert 'another commit' in str(e)
 else:raise AssertionError('bad ref')
 assert assets==saved
 lane('macos')
 assert len(assets)==6
 state['immutable']=True
 try: lane('macos','immutable replacement')
 except ValueError as e: assert 'different' in str(e)
 else: raise AssertionError('immutable asset replaced')
 # No missing asset can be appended to a genuinely immutable Release.
 checksum=assets.pop('SHA256SUMS.macos')
 try: lane('macos')
 except sp.CalledProcessError: pass
 else: raise AssertionError('immutable asset appended')
 assert 'SHA256SUMS.macos' not in assets
 assets['SHA256SUMS.macos']=checksum
 print('immutable release rejects new and replacement assets')
 print('concurrent platform publication, idempotent retry, no-clobber, wrong-SHA rejection, late macOS passed')
