
import os
import json

class TrivyData:
    def __init__(self, my_dir):
        self.my_dir = my_dir

    def target(self, filename):
        return os.path.join(self.my_dir, os.path.splitext(filename)[0] + ".json")

    def read_report(self, filename):
        with open(self.target(filename), "r", encoding="utf-8") as f:
            return json.load(f)

    def get_results(self, filename):
        raw_data = self.read_report(filename)
        parsed = {}
        count = 1
        for result in raw_data.get("Results") or []:
            # "Misconfigurations" is missing/null when a target has no findings
            for m in result.get("Misconfigurations") or []:
                if m.get("Status", "FAIL") != "FAIL":
                    continue
                parsed[str(count)] = {
                    "category": m.get("Type", "") or result.get("Type", ""),
                    "severity": m.get("Severity", ""),
                    "error_name": m.get("Title", "") or m.get("ID", ""),
                }
                count += 1
        return {"failed_checks_count": len(parsed), "failed_checks": parsed}

    # debugging
    def show_me_data(self, results):
        for i, check in results["failed_checks"].items():
            print(f"Check {i}:\n")
            print(f"Category: {check['category']}\n")
            print(f"Severity: {check['severity']}\n")
            print(f"Error Name: {check['error_name']}\n\n")



dir="C:\\Users\\PC\\Desktop\\Workshop\\Workshop_CSLab\\Trivy_Reports"
trivy_data = TrivyData(dir)
my_data= trivy_data.get_results("1openai_gpt-oss-20b_code.tf")
trivy_data.show_me_data(my_data)

