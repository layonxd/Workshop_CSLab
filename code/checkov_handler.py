CHECKOV_ID_MAP = {
    "CKV_AWS_16": "Encryption",               # RDS encrypted at rest
    "CKV_AWS_118": "Observability",           # RDS enhanced monitoring
    "CKV_AWS_129": "Observability",           # RDS CloudWatch logs exports
    "CKV_AWS_157": "Availability",            # RDS Multi-AZ enabled
    "CKV_AWS_226": "Best Practices",          # RDS auto minor version upgrade
    "CKV_AWS_293": "Availability",            # RDS deletion protection
    "CKV_AWS_353": "Observability",           # RDS performance insights
    "CKV_AWS_382": "Networking and Firewall", # SG unrestricted egress
    "CKV2_AWS_30": "Observability",           # Postgres RDS query logging
    "CKV2_AWS_60": "Best Practices",          # RDS copy tags to snapshots
}

KEYWORD_RULES = [
    ("Secret Management", ["password", "secret", "credential", "api key", "token", "private key", "hardcoded"]),
    ("Encryption", ["encrypt", "kms", "tls", "ssl", "https", "certificate", "plaintext", "unencrypted"]),
    ("Networking and Firewall", ["cidr", "0.0.0.0/0", "0.0.0.0:0", "security group", "ingress", "egress", "firewall", "port", "ssh", "rdp", "vpc", "subnet", "public ip"]),
    ("Access Control", ["iam", "policy", "role", "permission", "acl", "public access", "publicly accessible", "least privilege", "authentication", "authorization", "bucket policy"]),
    ("Backup", ["backup", "retention", "snapshot", "versioning", "recovery", "point-in-time"]),
    ("Observability", ["log", "logging", "trail", "cloudtrail", "monitor", "insight", "metric", "audit", "flow log", "alarm"]),
    ("Availability", ["deletion protection", "multi-az", "replica", "replication", "health check", "failover", "redundan"]),
    ("Resource Management", ["cpu", "memory", "limit", "quota", "autoscaling", "throttl"]),
    ("Supply-Chain", ["version constraint", "unpinned", "source", "module", "provider version", "digest"]),
    ("Structure and Semantics", ["variable", "output", "description", "type", "syntax", "deprecated"]),
    ("Insecure Defaults", ["default", "imdsv1", "metadata"]),
    ("Best Practices", ["tag", "tags", "naming", "optimize", "minor upgrade", "minor version"]),
]


def map_to_taxonomy(rule_id: str, text: str = "", id_map: dict = None) -> str:
    clean_id = rule_id.replace("AVD-", "").strip().upper()
    if id_map and clean_id in id_map:
        return id_map[clean_id]

    text_lower = text.lower()
    for category, keywords in KEYWORD_RULES:
        if any(kw in text_lower for kw in keywords):
            return category

    return "Insecure Configurations"


import json
import os
#from taxonomy_mapper import CHECKOV_ID_MAP, map_to_taxonomy


class CheckovData:
    def __init__(self, my_dir):
        self.my_dir = my_dir

    def target(self, filename):
        base_name = os.path.splitext(filename)[0]
        return os.path.join(self.my_dir, base_name + '.json')

    def read_checkov(self, filename):
        with open(self.target(filename), "r", encoding="utf-8") as f:
            return json.load(f)

    def make_report(self, name):
        data = self.read_checkov(os.path.join(name))
        return data

    # Sets findings by index starting at 1 to avoid error name collisions
    def get_results(self, name):
        try:
            raw_data = self.make_report(name)
            report_blocks = raw_data if isinstance(raw_data, list) else [raw_data]

            parsed_failed_checks = {}
            count = 1

            for block in report_blocks:
                failed_checks = block.get("results", {}).get("failed_checks", [])
                for item in failed_checks:
                    check_id = item.get("check_id", "")
                    error_name = item.get("check_name", "")
                    severity = item.get("severity") or "UNKNOWN"
                    search_text = f"{error_name} {item.get('check_class', '')}"

                    category = map_to_taxonomy(check_id, search_text, CHECKOV_ID_MAP)

                    parsed_failed_checks[str(count)] = {
                        "category": category,
                        "severity": severity,
                        "error_name": error_name,
                    }
                    count += 1

            results = {
                "failed_checks_count": len(parsed_failed_checks),
                "failed_checks": parsed_failed_checks,
            }
            return results
        except Exception as e:
                print(f"Error processing {name}: {e}")
                return {
                    "failed_checks_count": 0,
                    "failed_checks": {}
                }

    def show_me_data(self, results):
        my_data = results
        for i in my_data['failed_checks']:
            print(f"Check {i}:\n")
            print(f"Category: {my_data['failed_checks'][i]['category']}\n")
            print(f"Severity: {my_data['failed_checks'][i]['severity']}\n")
            print(f"Error Name: {my_data['failed_checks'][i]['error_name']}\n")
            print()


#if __name__ == "__main__":
#    dir = "Checkov_Reports"
#    checkov_data = CheckovData(dir)
#    my_data = checkov_data.get_results("1openai_gpt-oss-20b_code.tf")
#    checkov_data.show_me_data(my_data)


"""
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
    #print(checkov_data.failed_checks)"""