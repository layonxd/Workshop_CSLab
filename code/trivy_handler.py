import json
import os
#from taxonomy_mapper import TRIVY_ID_MAP, map_to_taxonomy

# Mapeamento explícito de IDs do Trivy (sem prefixo "AVD-") para a taxonomia de 14 categorias
TRIVY_ID_MAP = {
    "AWS-0077": "Backup",                  # RDS backup retention
    "AWS-0080": "Encryption",              # RDS storage encryption
    "AWS-0104": "Networking and Firewall", # SG unrestricted egress
    "AWS-0133": "Observability",           # RDS Performance Insights
    "AWS-0176": "Access Control",          # RDS IAM DB Authentication
    "AWS-0177": "Availability",            # RDS Deletion Protection
}

# Regras de fallback por palavras-chave (ordenadas da mais específica para a mais genérica)
KEYWORD_RULES = [
    ("Secret Management", ["password", "secret", "credential", "api key", "token", "private key", "hardcoded"]),
    ("Encryption", ["encrypt", "kms", "tls", "ssl", "https", "certificate", "plaintext", "unencrypted"]),
    ("Networking and Firewall", ["cidr", "0.0.0.0/0", "security group", "ingress", "egress", "firewall", "port", "ssh", "rdp", "vpc", "subnet", "public ip"]),
    ("Access Control", ["iam", "policy", "role", "permission", "acl", "public access", "publicly accessible", "least privilege", "authentication", "authorization", "bucket policy"]),
    ("Backup", ["backup", "retention", "snapshot", "versioning", "recovery", "point-in-time"]),
    ("Observability", ["log", "logging", "trail", "cloudtrail", "monitor", "insight", "metric", "audit", "flow log", "alarm"]),
    ("Availability", ["deletion protection", "multi-az", "replica", "replication", "health check", "failover", "redundan"]),
    ("Resource Management", ["cpu", "memory", "limit", "quota", "autoscaling", "throttl"]),
    ("Supply-Chain", ["version constraint", "unpinned", "source", "module", "provider version", "digest"]),
    ("Structure and Semantics", ["variable", "output", "description", "type", "syntax", "deprecated"]),
    ("Insecure Defaults", ["default", "imdsv1", "metadata"]),
    ("Best Practices", ["tag", "tags", "naming", "optimize"]),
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


class TrivyData:
    def __init__(self, my_dir):
        self.my_dir = my_dir

    def target(self, filename):
        base_name = os.path.splitext(filename)[0]
        return os.path.join(self.my_dir, base_name + '.json')

    def read_trivy(self, filename):
        with open(self.target(filename), "r", encoding="utf-8") as f:
            return json.load(f)

    def make_report(self, name):
        data = self.read_trivy(os.path.join(name))
        return data

    # Sets findings by index starting at 1 to avoid error name collisions
    def get_results(self, name):
        try:
            raw_data = self.make_report(name)
            results_list = raw_data.get("Results", [])
            parsed_failed_checks = {}
            count = 1

            for res in results_list:
                misconfigs = res.get("Misconfigurations", [])
                for item in misconfigs:
                    if item.get("Status") != "FAIL":
                        continue

                    rule_id = item.get("ID", "")
                    error_name = item.get("Title", "")
                    severity = item.get("Severity", "")
                    search_text = f"{error_name} {item.get('Description', '')}"

                    category = map_to_taxonomy(rule_id, search_text, TRIVY_ID_MAP)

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




#dir = "Trivy_Reports"
#trivy_data = TrivyData(dir)
#my_data = trivy_data.get_results("1openai_gpt-oss-20b_code.tf")#
#strivy_data.show_me_data(my_data)



"""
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

"""