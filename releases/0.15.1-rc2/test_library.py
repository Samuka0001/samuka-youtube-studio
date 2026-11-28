import unittest,tempfile,json
from pathlib import Path
from library_local import record,add,search,save
class Library(unittest.TestCase):
 def setUp(self):self.d={'videoId':'abcdefghijk','channel':'Canal','rows':[{'start':12.5,'text':'Gestão de negócios'}]};self.r=record(self.d,'Cliente')
 def test_dedupe(self):
  db=[];self.assertTrue(add(db,self.r));self.assertFalse(add(db,self.r));self.assertEqual(len(db),1)
 def test_search(self):self.assertEqual(search([self.r],'gestao')[0]['url'],'https://www.youtube.com/watch?v=abcdefghijk&t=12s')
 def test_filters(self):self.assertEqual(search([self.r],'gestao','outro'),[]);self.assertEqual(len(search([self.r],'gestao','cliente','canal')),1)
 def test_invalid(self):
  with self.assertRaises(ValueError):record({**self.d,'videoId':'bad'},'Cliente')
 def test_persistence(self):
  with tempfile.TemporaryDirectory() as d:
   p=Path(d)/'db.json';save(p,[self.r]);self.assertEqual(json.loads(p.read_text()),[self.r])
 def test_clients(self):
  db=[self.r];self.assertTrue(add(db,record(self.d,'Outro')))
if __name__=='__main__':unittest.main()
