import math
import unittest
import acceptance as rules


def good(index):
    return dict(mean=50,lower=1,batches=[5,95],cells=dict.fromkeys(rules.cells(index),50))


class Gates(unittest.TestCase):
    def test_nineteen(self):
        results = {i:good(i) for i in range(1,20)}
        self.assertTrue(rules.directions(results))
        for i,g in results.items():
            self.assertTrue(rules.check(i,g))
            self.assertFalse(rules.check(i,dict(g,lower=rules.LOWER.get(i,0))))
            if i in rules.THRESHOLD:
                self.assertFalse(rules.check(i,dict(g,mean=rules.THRESHOLD[i]-.001)))
                self.assertFalse(rules.check(i,dict(g,batches=[0,100])))
            if i in (7,8):
                self.assertTrue(rules.check(i,dict(g,mean=-.02,lower=-.029)))
        results[10]['cells']['medium-Rock'] = -200
        self.assertFalse(rules.directions(results))
        results[10] = good(10)
        results[9]['cells'] = {k:500 if k[-1]=='C' else -1 for k in rules.MAIN}
        self.assertFalse(rules.directions(results))

    def test_round(self):
        self.assertAlmostEqual(rules.alpha(),.05/114)
        self.assertEqual(math.ceil(500/rules.alpha()),1140000)
        self.assertAlmostEqual(rules.t_critical(29,.025),2.045229642,places=6)
        self.assertEqual(rules.requested(1,dict.fromkeys(rules.MAIN,[-1,1])),30)
        with self.assertRaises(ValueError):
            rules.requested(9,dict.fromkeys(rules.MAIN,[0,0]))
        with self.assertRaises(ValueError):
            rules.estimate(9,[{},{}],30,1)
        with self.assertRaises(ValueError):
            rules.alpha(1)

    def test_reserve(self):
        hours = dict.fromkeys(('main','table','equal','duel_c4','duel_r9','free','night',
                               'challengers','audit','stats','io','delivery'),50)
        self.assertTrue(rules.fits(hours,720,0))
        self.assertFalse(rules.fits(hours,719,1))
        self.assertFalse(rules.fits(hours,720,1))
        hours.pop('audit')
        self.assertFalse(rules.fits(hours,720,0))

    def test_synthetic_rotated_matches(self):
        key, = rules.cells(7)
        batches = [{key:[-.25,0,.25]*10},{key:[-.25,0,.25]*10}]
        result = rules.estimate(7,batches,30,417)
        self.assertEqual(result['draws'],1140000)
        self.assertEqual(result['mean'],0)
        self.assertEqual(result['lower'],min(result['guard'],result['bootstrap']))
        self.assertLess(result['lower'],result['ci95'][0])
        self.assertLess(result['ci95'][0],0)
        self.assertGreater(result['ci95'][1],0)
        self.assertFalse(rules.check(7,result))
        with self.assertRaises(ValueError):
            rules.estimate(7,batches,31,417)


if __name__=='__main__':
    unittest.main()
