import hashlib
import unittest
import import_ipl_road_graph as ipl
from test_import_road_graph import receipt

A=(0,0,0); B=(100,0,0); C=(100,110,0); D=(200,110,0)
def row(k,n,p,left=1,right=1,tier=1,flags=0):
    return ','.join(str(i) for i in (k,n,0,*[i*16 for i in p],0,left,right,tier,flags,1,0))

def group(rows,kind=1):
    return '\n'.join([f'{kind},-1',*rows,*([row(0,-1,A)]*(12-len(rows)))])
def data(extra=None,pair=B):
    gs=[group([row(2,1,A),row(1,-1,B)]),group([row(1,1,pair),row(2,-1,C)])]
    return ('path\n'+'\n'.join(gs+([extra] if extra else []))+'\nend\n').encode()
def build(raw,change=None):
    b=receipt(b'')
    del b['sdrdSHA256']
    b.update(iplSHA256={'paths.ipl':hashlib.sha256(raw).hexdigest()},
             surveyedRoadNodes=[dict(label=k,x=x,y=y,z=z) for k,(x,y,z) in zip('ABC',[A,B,C])])
    b.update(change or {})
    return ipl.build({'paths.ipl':raw},b,'a'*64)

class IPLTests(unittest.TestCase):
    def test_exact_external_stitch_and_nominal_weights(self):
        graph,stats=build(data())
        self.assertEqual((len(graph['nodes']),len(graph['edges']),stats['externalMatches']),(3,4,1))
        self.assertEqual(sorted(e['seconds'] for e in graph['edges']),[5,5,5.5,5.5])
    def test_z_separation_and_ambiguous_joins(self):
        graph,stats=build(data(pair=(100,0,20)))
        self.assertEqual((len(graph['nodes']),stats['externalMatches']),(4,0))
        graph,stats=build(data(extra=group([row(1,1,B),row(2,-1,D)])))
        self.assertEqual((len(graph['nodes']),stats['externalMatches']),(6,0))
    def test_oneway_uncertain_or_closed_is_omitted(self):
        for kw in ({'left':0},{'flags':2}):
            g,s=build(data(extra=group([row(2,1,D,**kw),row(2,-1,(300,110,0))])))
            self.assertEqual((len(g['nodes']),s['omittedGroups']),(3,1))
        for kind in (0,2):
            g,s=build(data(extra=group([row(2,1,D),row(2,-1,(300,110,0))],kind)))
            self.assertEqual((len(g['nodes']),s['carGroups']),(3,2))
    def test_incomplete_untrusted_and_off_map_rejected(self):
        with self.assertRaises(ValueError): build(data()[:-5])
        for change in ({'iplSHA256':{}},{'surveyedRoadNodes':[]},{'verifiedOnTargetMap':False},
                       {'surveyedRoadNodes':[dict(label='road',x=x,y=y,z=z+60) for x,y,z in [A,B,C]]},
                       {'surveyedRoadNodes':[dict(label='road',x=0,y=0,z=0)]*3}):
            with self.subTest(change=change), self.assertRaises(ValueError): build(data(),change)
        with self.assertRaises(ValueError): build(data(extra=group([row(2,7,D)])))

if __name__=='__main__': unittest.main()
