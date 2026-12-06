import checkov_handler as ch
import trivy_handler as th
import Kics_handler as kcs
from main import make_tf_report
import os 
import datetime
import json

di="Returns"
trivy_di="Trivy_Reports"
checkov_di = "Checkov_Reports"
kics_di = "Kics_Reports"
val_di = "Validation_Reports"
raw_di = os.path.abspath(di)
raw_kiks = os.path.abspath(kics_di)







checkov_data = ch.CheckovData(checkov_di)
trivy_data = th.TrivyData(trivy_di)
kics_data = kcs.KicsData(kics_di)




_timestamp = datetime.now().strftime("%m-%d_%H-%M-%S")

#return results of multiple tools for 1 file 

for name in os.listdir("returns"):
    if name.endswith("_code.tf"):
        rep=make_tf_report(name)
        if rep is None:
            continue
        with open(f"fat_report\\all_results_{_timestamp}.txt", mode="a", encoding="utf-8") as file:
            file.write(f"Results for {name}:\n{json.dumps(rep, indent=2)}\n\n")
        """
        checkov_results = checkov_data.get_results(name)
        trivy_results = trivy_data.get_results(name)
        kics_results = kics_data.get_results(name)
        
        print(f"Results for {name}:")
        print(json.dumps(rep, indent=2))
        file = open("Trivy_Reports", mode="w+", encoding="utf-8")
        file.write(json.dumps(rep, indent=2))
        file.close()
        """


        