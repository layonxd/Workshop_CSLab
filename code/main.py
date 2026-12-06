from ast import If
from importlib.resources import path

import secrets_local
import helpers as h
from groq import Groq
import time as t 
import code_extraction as ce
import os
import checkov_handler as ch
import trivy_handler as th
import Kics_handler as kcs
import json
from datetime import datetime
import tf_validato as tfv
import limpar_reports as lr

KEY=secrets_local.get_key()


client = Groq(
    api_key=KEY
)


MODELS=["openai/gpt-oss-120b", "openai/gpt-oss-20b","qwen/qwen3.8-27b"]
NUMBER_OF_TEST_CASES=1
NUMBER_OF_TRIALS=2
N_SYSTEM_PROMPTS=2
RUN_AND_TEST=True
MOCK_LIST=['./Returns/1openai_gpt-oss-120b.txt', './Returns/1openai_gpt-oss-20b.txt']
GOT_TESTS=[]


di="Returns"
trivy_di="Trivy_Reports"
checkov_di = "Checkov_Reports"
kics_di = "Kics_Reports"
val_di = "Validation_Reports"
fat_di = "fat_report"
raw_di = os.path.abspath(di)
raw_kiks = os.path.abspath(kics_di)
print(raw_kiks)
#raw_kiks="C:\\Users\\PC\\Desktop\\Workshop\\Workshop_CSLab"
#raw_kiks="C:\\Users\\lenovo\\OneDrive\\Ambiente de Trabalho\\Universidade\\Mestrado\\LC\\Workshop\\Workshop_CSLab"


def ask_model(_model, _sys_prompt, _user_prompt):
    response = client.chat.completions.create(
            model=_model,
            messages=[
                {"role": "system", "content": _sys_prompt},
                {"role": "user", "content": _user_prompt}
            ],
            temperature=0.2,
            top_p=1,
            max_completion_tokens=8000,
            reasoning_effort="medium",
            include_reasoning=True,
            stream=False
        )
    return response

def make_tf_report(name):
    if name.endswith("_code.tf"):
            checkov_results = checkov_data.get_results(name)
            trivy_results = trivy_data.get_results(name)
            kics_results = kics_data.get_results(name)
            returns={
                "checkov_results": checkov_results,
                "trivy_results": trivy_results,
                "kics_results": kics_results
            }
            return returns
    else:
        return None
    




#setup required directories
for d in (trivy_di, checkov_di, kics_di, val_di,di,fat_di):
    os.makedirs(d, exist_ok=True)


lr.limpar_pastas()

if RUN_AND_TEST:
    for i in range(1, NUMBER_OF_TEST_CASES + 1):
        for _model in MODELS:
            for j in range(1, N_SYSTEM_PROMPTS + 1):
                _sys_prompt = h.get_a_system_prompt(j)#if more than 1 system prompt is needed, change the 1 to i/j
                _user_prompt = h.get_a_user_prompt(i)
                for _ in range(1,NUMBER_OF_TRIALS+1):
                    try:
                        response = ask_model(_model, _sys_prompt, _user_prompt)
                        test=h.return_manager(response, user_prompt=_user_prompt, system_prompt=_sys_prompt, model=_model,index=i,_round=_, system_prompt_id=j)
                        GOT_TESTS.append(test)
                    except Exception as e:
                        print(f"Error in  {_model} for test case {i} run {_}: {e}")
                        t.sleep(60)
                        continue
                    t.sleep(10)



print(f"Running tests")
if RUN_AND_TEST:
    test_list=GOT_TESTS
else :
    test_list=MOCK_LIST
for i in test_list:
    try:
        ce.extract(i)
    except Exception as e:
        print(f"Error in extracting code for {i}: {e}")
        continue
    


"""
for name in os.listdir(di):
    if name.endswith("_code.tf"):
        tf_file = os.path.join(di, name)

        # 1. Validação sintática e estrutural (Terraform Validate)
        is_valid, val_errors = tfv.validate_tf(tf_file, val_di)
"""

print(f"Running security scans for Terraform files in {di}...")
print(f"out is {raw_kiks}")

os.system("docker rm -f kics_runner >nul 2>&1")
os.system(
    f'docker run -d --rm --name kics_runner --entrypoint tail '
    f'-v "{raw_di}:/in" -v "{raw_kiks}:/out" '
    f'checkmarx/kics:latest -f /dev/null >nul'
)


for name in os.listdir("returns"):
    if name.endswith("_code.tf"):
        #print(name)
        os.system(f'trivy config --format json --output "{trivy_di}\\{name[:-3]}.json" "{di}\\{name}"')


        os.system(f'checkov -f "{di}\\{name}" --framework terraform -o json > "{checkov_di}\\{name[:-3]}.json"')
        print(f"Running security scan for {name}...")
        os.system(
            f'docker exec kics_runner kics scan -p "/in/{name}" '
            f'-t Terraform --disable-secrets --silent --no-progress --log-level ERROR '
            f'--report-formats json -o /out --output-name "{os.path.splitext(name)[0]}.json"'
        )
os.system("docker rm -f kics_runner >nul 2>&1")

checkov_data = ch.CheckovData(checkov_di)
trivy_data = th.TrivyData(trivy_di)
kics_data = kcs.KicsData(kics_di)




_timestamp = datetime.now().strftime("%m-%d_%H-%M-%S")

#return results of multiple tools for 1 file 
with open(f"fat_report\\all_results_{_timestamp}.txt", mode="a", encoding="utf-8") as file:
    for name in os.listdir(di):
        if name.endswith("_code.tf"):
            rep=make_tf_report(name)
            if rep is None:
                print(f"Skipped {name}")
                continue
            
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


            