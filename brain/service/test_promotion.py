import unittest
from supina_brain.promotion import assess_evidence,upper_unknown_bound
class PromotionTests(unittest.TestCase):
    def report(self):
        return dict(protocol_id="fixed",dataset_kind="independent_field_photos",identity_disjoint=True,unknown_protocol="independent_unknown_identities",test_identities=50,top1=.9,known_accept=.8,unknown_accept=0.,unknown_trial_unit="independent_identity",unknown_errors=0,unknown_trials=300)
    def test_small_zero_error_sample(self):
        r=self.report();r["unknown_trials"]=14
        a=assess_evidence(r,r)
        self.assertEqual(a["status"],"research_only")
        self.assertGreater(a["unknown_upper_95"],.19)
    def test_large_sample(self):
        r=self.report();a=assess_evidence(r,r)
        self.assertEqual(a["status"],"eligible_for_manual_review")
        self.assertFalse(a["automatic_activation"])
    def test_auxiliary_rejected(self):
        r=self.report();r["dataset_kind"]="melops"
        self.assertEqual(assess_evidence(r,r)["status"],"research_only")
    def test_regression_rejected(self):
        r=self.report();b=dict(r,top1=.95)
        self.assertEqual(assess_evidence(r,b)["status"],"research_only")
    def test_inconsistent_counts(self):
        r=self.report();r["unknown_errors"]=1
        self.assertIn("missing_or_invalid_independent_unknown_counts",assess_evidence(r,r)["reasons"])
