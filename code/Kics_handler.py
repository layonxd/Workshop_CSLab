import json
import os

##takes a dir to instantiate the class, then takes a filename to read the file and return the data
class KicsData:
    def __init__(self, my_dir):
        self.my_dir = my_dir
    

    def target(self,filename):
        base_name = os.path.splitext(filename)[0]
        return os.path.join(self.my_dir, base_name + '.json')


    def read_kics(self,filename):
        with open(self.target(filename), "r", encoding="utf-8") as f:
            return json.load(f)
    

    def make_report(self, name):
        data = self.read_kics(os.path.join(name))
        return data

    #sets finings by index starting at 1 to avoid error name collisions
    def get_results(self,name):
        try:
            raw_data = self.make_report(name)
            failed_checks = raw_data.get("queries", {})
            parsed_failed_checks={}
            count=1
            for i in failed_checks:
                error_name = i.get("query_name", "")
                category = i.get("category", "")
                severity = i.get("severity", "")
                parsed_failed_checks[str(count)] = {
                    "category": category,
                    "severity": severity,
                    "error_name": error_name
                }
                count+=1
            results = {
                "failed_checks_count": len(failed_checks),
                "failed_checks": parsed_failed_checks
            }
            return results
        except Exception as e:
                        print(f"Error processing {name}: {e}")
                        return {
                            "failed_checks_count": 0,
                            "failed_checks": {}
                        }


    def show_me_data(self,results):
        my_data= results
        for i in my_data['failed_checks']:
            print(f"Check {i}:\n")
            print(f"Category: {my_data['failed_checks'][i]['category']}\n")
            print(f"Severity: {my_data['failed_checks'][i]['severity']}\n")
            print(f"Error Name: {my_data['failed_checks'][i]['error_name']}\n")
            print() 





#dir="Kics_Reports"
#kics_data = KicsData(dir)
#my_data= kics_data.get_results("1openai_gpt-oss-20b_code.tf")
#kics_data.show_me_data(my_data)

