import unittest
from console_events import collect,ConsoleError
class TestConsole(unittest.TestCase):
    def test_real_events(self):
        def request(path,token):
            if "/jobs?" in path:
                return {"jobs":[{"steps":[{"name":"Train neural network","status":"in_progress","started_at":"2026-12-07T14:00:02Z"},{"name":"Prepare data","status":"completed","conclusion":"success","started_at":"2026-12-07T14:00:00Z","completed_at":"2026-12-07T14:00:01Z"}]}]}
            return {"workflow_runs":[{"id":10,"path":".github/workflows/supina-carp-neural.yml","head_branch":"brain-lab-v1","status":"in_progress","created_at":"2026-12-07T13:59:59Z","run_started_at":"2026-12-07T14:00:00Z"},{"id":11,"path":".github/workflows/unrelated.yml","head_branch":"brain-lab-v1","status":"in_progress"},{"id":12,"path":".github/workflows/supina-carp-neural.yml","head_branch":"main","status":"in_progress"}]}
        s=collect(request=request)
        self.assertEqual([x["id"] for x in s["active"]],[10])
        self.assertEqual(s["details"][10],["Train neural network"])
        self.assertEqual(s["events"][-1]["time"],"2026-12-07T14:00:02Z")
        self.assertFalse(any(x["level"]=="SUCCESS" and x["message"]=="Train neural network" for x in s["events"]))
    def test_unavailable(self):
        def fail(path,token):raise ConsoleError("offline")
        with self.assertRaises(ConsoleError):collect(request=fail)
    def test_idle(self):
        self.assertFalse(collect(request=lambda *_:{"workflow_runs":[]})["active"])
if __name__=="__main__":unittest.main()
