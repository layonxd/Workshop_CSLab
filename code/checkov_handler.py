import json
import os

class CheckovData():
    def __init__(self, data):
        self.data = data
        self.failed_checks = data.get("results", {}).get("failed_checks", [])
        self.passed_checks = data.get("results", {}).get("passed_checks", [])


def read_checkov(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def make_report(name):
    data = read_checkov(os.path.join("Checkov_Reports", name))
    return CheckovData(data)

for name in os.listdir("Checkov_Reports"):
    checkov_data = make_report(name)
    print(len(checkov_data.failed_checks))
    #print(checkov_data.failed_checks)