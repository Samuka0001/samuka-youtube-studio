from test_retry import ns
import unittest
from unittest.mock import Mock
class Organization(unittest.TestCase):
 def test_name(self): self.assertEqual(ns['cut_name']('v','j',1,{'title':'Assunto'},True),'1 - Assunto.mp4')
 def test_legacy(self): self.assertEqual(ns['cut_name']('v','j',1,{}),'v-j-001.mp4')
 def test_safe(self): self.assertEqual(ns['safe_name']('CON','x'),'_CON'); self.assertNotIn('/',ns['safe_name']('../a/b','x'))
 def test_distinct(self):
  d={'title':'Mesmo','videoId':'abcdefghijk'}; self.assertNotEqual(ns['production_path'](d,'a'),ns['production_path'](d,'b'))
 def test_retry(self): self.assertEqual(list(ns['existing_cuts']([{'Name':'1 - A.mp4','Size':2}],'v','j',[{'title':'A'},{'title':'B'}],True)),['1 - A.mp4'])
 def test_folder(self):
  old=ns['drive']; mock=Mock(return_value='[{"Name":"A","ID":"id"}]'); ns['drive']=mock
  try: self.assertEqual(ns['ensure_folder']('parent','A'),'id'); self.assertFalse(any('mkdir' in c.args for c in mock.call_args_list))
  finally: ns['drive']=old
if __name__=='__main__': unittest.main()
