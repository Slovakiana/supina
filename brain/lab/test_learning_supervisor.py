import copy,unittest
from learning_supervisor import decision_evidence,decision_replay,rate

class SupervisorTest(unittest.TestCase):
    def test_evidence(self):
        baseline=dict(known_queries=10,unknown_queries=10,known_correct_accept=.7,known_wrong_accept=0.,unknown_accept=0.,second_region_requested=.8)
        candidate=dict(baseline,known_correct_accept=.8)
        report={"results":{"cosine_baseline":{"validation":baseline,"test":baseline},"learned_evidence":{"validation":candidate,"test":candidate}}}
        self.assertEqual(decision_evidence(report)["decision"],"eligible_for_independent_validation")
        worse=copy.deepcopy(report)
        worse["results"]["learned_evidence"]["test"]["unknown_accept"]=.1
        self.assertEqual(decision_evidence(worse)["decision"],"retain_baseline")
        with self.assertRaises(ValueError):rate(float("nan"))
    def test_replay(self):
        def m(c):return dict(queries=10,correct=c,top1=c/10)
        initial={k:m(7) for k in ("old","new","combined","validation","test")}
        replay=dict(initial,new=m(9),combined=m(8))
        new_only=dict(replay,old=m(6))
        report=dict(old_ids=["a"],new_ids=["b"],validation_ids=["c"],test_ids=["d"],fit_sessions=["01","02","03"],results={k:{"metrics":v} for k,v in (("initial",initial),("new_only",new_only),("replay",replay))})
        result=decision_replay(report)
        self.assertEqual(result["new_only"]["decision"],"retain_initial")
        self.assertEqual(result["replay"]["decision"],"eligible_for_independent_validation")
        report["test_ids"]=["a"]
        with self.assertRaises(ValueError):decision_replay(report)
if __name__=="__main__":unittest.main()
