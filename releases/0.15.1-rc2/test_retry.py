import unittest
from pathlib import Path
from unittest.mock import Mock
s=next(Path(__file__).parent.glob('*.cmd')).read_text().split('::SAMUKA_PY\n',1)[1]
compile(s,'worker','exec')
ns={'__name__':'test_worker'}
exec(s,ns)
class Retry(unittest.TestCase):
 def test_missing(self):
  f=ns['existing_cuts']; j='job'; v='video'; cuts=[{}, {}, {}]; name=lambda i:f'{v}-{j}-{i:03d}.mp4'; items=[{'Name':name(1),'Size':10},{'Name':name(3),'Size':20}]; existing=f(items,v,j,cuts); self.assertEqual([i for i in range(1,4) if name(i) not in existing],[2])
 def test_duplicate(self):
  x={'Name':'video-job-001.mp4','Size':10}; self.assertRaises(ValueError,ns['existing_cuts'],[x,x],'video','job',[{}])
 def test_empty(self):
  self.assertRaises(ValueError,ns['existing_cuts'],[{'Name':'video-job-001.mp4','Size':0}],'video','job',[{}])
 def test_other_job(self):
  self.assertEqual(ns['existing_cuts']([{'Name':'video-other-001.mp4','Size':10}],'video','job',[{}]),{})
 def test_stable(self):
  self.assertEqual(ns['cut_id']('job',2),'job-002')
if __name__=='__main__':unittest.main()
