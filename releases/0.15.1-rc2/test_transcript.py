import unittest
from transcript_local import rows_from_json,srt_rows,validate,extract
class Tests(unittest.TestCase):
 def test_json(self): self.assertEqual(rows_from_json({'events':[{'tStartMs':1250,'segs':[{'utf8':'Olá'}]}]})[0]['start'],1.25)
 def test_srt(self): self.assertEqual(srt_rows('1\n00:01:02,500 --> 00:01:03,000\nOlá')[0]['start'],62.5)
 def test_empty(self):
  with self.assertRaises(ValueError): validate([])
 def test_order(self):
  with self.assertRaises(ValueError): validate([{'start':2,'text':'a'},{'start':1,'text':'b'}])
 def test_id(self):
  with self.assertRaises(ValueError): extract('bad')
if __name__=='__main__': unittest.main()
