import unittest,json
from ollama_local import analyze
class Test(unittest.TestCase):
 def call(self,path,payload=None):
  if path=='/api/tags': return {'models':[{'name':'local'}]}
  assert payload['keep_alive']==0 and payload['options']['num_thread']==2
  return {'done':True,'response':json.dumps({'cuts':[{'startId':1,'endId':2}]})}
 def test_valid(self): self.assertEqual(len(analyze('prompt','local',call=self.call)['cuts']),1)
 def test_missing(self): self.assertRaises(ValueError,analyze,'prompt','missing',4096,self.call)
 def test_long(self): self.assertRaises(ValueError,analyze,'x'*9000,'local',4096,self.call)
 def test_incomplete(self): self.assertRaises(ValueError,analyze,'prompt','local',4096,lambda p,x=None:self.call(p,x) if x is None else {'done':False})
 def test_empty(self): self.assertRaises(ValueError,analyze,'prompt','local',4096,lambda p,x=None:self.call(p,x) if x is None else {'done':True,'response':'{"cuts":[]}'})
if __name__=='__main__': unittest.main()
