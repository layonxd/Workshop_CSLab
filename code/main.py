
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

from google import genai




KEY=secrets_local.get_key()
GKEY=secrets_local.get_gkey()

client = Groq(
    api_key=KEY
)
clientg = genai.Client(
    api_key=GKEY
)



MODELS=["openai/gpt-oss-120b",
        "openai/gpt-oss-20b",
        "gemma-4-31b-it",
        "qwen/qwen3.8-27b"
]


GMODELS = [
    "gemma-4-31b-it",        # main workhorse, ~14k calls/day
    "gemma-4-26b-a4b-it",    # second option, same quotas
    "gemini-3.1-flash-lite", # fallback for long prompts
]

NUMBER_OF_TEST_CASES=5
NUMBER_OF_TRIALS=1
N_SYSTEM_PROMPTS=2
RUN_AND_TEST=True
MOCK_LIST=['./Returns/1openai_gpt-oss-120b.txt', './Returns/1openai_gpt-oss-20b.txt']

JUST_BOTS=False

di="Returns"
trivy_di="Trivy_Reports"
checkov_di = "Checkov_Reports"
kics_di = "Kics_Reports"
val_di = "Validation_Reports"
fat_di = "fat_report"
raw_di = os.path.abspath(di)
raw_kiks = os.path.abspath(kics_di)




def make_user_prompt(code=None,issues=None):
    if code is None:
        return -1 
    if issues is None:
        return -1 

    return (
        "Fix the errors in the code below and return the full corrected code, "
        "keeping the same functionality.\n\n"
        "CODE:\n"
        f"{code}\n\n"
        "ISSUES:\n"
        f"{issues}\n"
    )





def ask_gmodel(_model, _sys_prompt, _user_prompt):
    response = clientg.models.generate_content(
    model=_model,   # use a name from your list
    contents=_sys_prompt + "\n\n" + _user_prompt,
    )
    print(response.text)
    return response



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

#lr.limpar_pastas()




#correr LLMS e salvar 
if RUN_AND_TEST:
    for i in range(1, NUMBER_OF_TEST_CASES + 1):
        for _model in MODELS:
            for j in range(1, N_SYSTEM_PROMPTS + 1):
                _sys_prompt = h.get_a_system_prompt(j)#if more than 1 system prompt is needed, change the 1 to i/j
                _user_prompt = h.get_a_user_prompt(i)
                for _ in range(1,NUMBER_OF_TRIALS+1):
                    if h.is_empty(user_prompt=_user_prompt, system_prompt=_sys_prompt, model=_model,index=i,_round=_, system_prompt_id=j):
                        try:
                            
                            if _model in GMODELS:
                                response = ask_gmodel(_model, _sys_prompt, _user_prompt)
                                test=h.greturn_manager(response, user_prompt=_user_prompt, system_prompt=_sys_prompt, model=_model,index=i,_round=_, system_prompt_id=j)
                            else:
                                response = ask_model(_model, _sys_prompt, _user_prompt)
                                test=h.return_manager(response, user_prompt=_user_prompt, system_prompt=_sys_prompt, model=_model,index=i,_round=_, system_prompt_id=j)

                        except Exception as e:
                            print(f"Error in  {_model} for test case {i} run {_} system_prompt {j}: {e}")
                            t.sleep(20)
                            continue
                        t.sleep(10)


if JUST_BOTS:
    quit()

"""
#TIRAR CODIGO 
test_list=[]
for name in os.listdir("returns"):
    if name.endswith(".txt"):
        print(name)
        test_list.append(f"./Returns/{name}")

for i in test_list:
    try:
        ce.extract(i)
    except Exception as e:
        print(f"Error in extracting code for {i}: {e}")
        continue
    """



def extract_all():
    for name in os.listdir("returns"):
        if name.endswith(".txt"):
            path = f"./Returns/{name}"
            if os.path.exists(path[:-4] + "_code.tf"):
                print("already exctracted")
                continue
            try:
                ce.extract(path)
            except Exception as e:
                print(f"Error in extracting code for {path}: {e}")

extract_all()

"""
validar se ficheiros sao válidos, se não forem, marcar com comentário no início do ficheiro e guardar em Validation_Reports
for name in os.listdir(di):
    if name.endswith("_code.tf"):
        tf_file = os.path.join(di, name)

        # 1. Validação sintática e estrutural (Terraform Validate)
        is_valid, val_errors = tfv.validate_tf(tf_file, val_di)
"""



def run_sast():

    #fazer scans 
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

            output_path_tr = os.path.join(trivy_di, f"{name[:-3]}.json")
            
            if os.path.exists(output_path_tr) and os.path.getsize(output_path_tr) > 0:
                print(f"trivy: already done for {name}, skipping")
            else:
                os.system(f'trivy config --format json --output "{trivy_di}\\{name[:-3]}.json" "{di}\\{name}"')


            output_path_chk = os.path.join(checkov_di, f"{name[:-3]}.json")

            if os.path.exists(output_path_chk) and os.path.getsize(output_path_chk) > 0:
                print(f"checkov: already done for {name}, skipping")
            else:
                os.system(f'checkov -f "{di}\\{name}" --framework terraform -o json > "{checkov_di}\\{name[:-3]}.json"')


            output_path_kcs = os.path.join(kics_di, f"{name[:-3]}.json")
                    
            if os.path.exists(output_path_kcs) and os.path.getsize(output_path_kcs) > 0:
                print(f"kics: already done for {name}, skipping")
            else:
                os.system(
                f'docker exec kics_runner kics scan -p "/in/{name}" '
                f'-t Terraform --disable-secrets --silent --no-progress --log-level ERROR '
                f'--report-formats json -o /out --output-name "{os.path.splitext(name)[0]}.json"'
                )
    os.system("docker rm -f kics_runner >nul 2>&1")

run_sast()



#fazer fat report
checkov_data = ch.CheckovData(checkov_di)
trivy_data = th.TrivyData(trivy_di)
kics_data = kcs.KicsData(kics_di)



def pick_findings(rep, per_tool=2):
    """Take the most severe findings from each tool in the report."""
    severity_order = ["CRITICAL", "HIGH", "MEDIUM", "LOW", "INFO"]
    lines = []

    for tool_key, tool_data in rep.items():
        tool_name = tool_key.replace("_results", "")
        findings = list(tool_data["failed_checks"].values())

        # most severe first; UNKNOWN or missing severity goes last
        findings.sort(key=lambda f: severity_order.index(f["severity"].upper())
                      if f["severity"].upper() in severity_order else 99)

        # if the tool has no real severities (Checkov), take only 1
        has_severities = any(f["severity"].upper() in severity_order for f in findings)
        how_many = per_tool if has_severities else 1

        picked_names = []
        for finding in findings:
            name = finding["error_name"]
            if name in picked_names:      # skip duplicates
                continue
            picked_names.append(name)
            lines.append(f"- [{finding['severity']}] {finding['category']}: {name[:90]} ({tool_name})")
            if len(picked_names) == how_many:
                break

    return "\n".join(lines)



if RUN_AND_TEST:
    for i in range(1, NUMBER_OF_TEST_CASES + 1):
        for _model in MODELS:
            for _ in range(1,NUMBER_OF_TRIALS+1):
                if h.is_empty(model=_model,index=i,_round=_, system_prompt_id=3):#save file is empty
                    sys_prompt_id_recursive=3
                    try:
                        if not h.is_empty(model=_model,index=i,_round=_, system_prompt_id=2):#target file has stuff //2 system prompt for baseline 
                            _sys_prompt = h.get_a_system_prompt(2)
                            target_file_name = h.make_save_path_code(_id =i,model= _model,_round= _, sys_prompt=2)

                            if not os.path.exists(target_file_name):
                                print(f"No code file yet for {target_file_name}, skipping")
                                continue


                            with open(target_file_name, encoding="utf-8") as f:
                                bad_code = f.read()


                            b_target_file_name = os.path.basename(target_file_name)
                            rep=make_tf_report(b_target_file_name)#construir code + analysis
                            short_rep=pick_findings(rep=rep)
                            if not short_rep:
                                print(f"No findings for {b_target_file_name}, skipping")
                                continue


                            
                            _user_prompt = make_user_prompt(code=bad_code,issues=short_rep)





                            if _model in GMODELS:
                                response = ask_gmodel(_model, _sys_prompt, _user_prompt)
                                test=h.greturn_manager(response, user_prompt=_user_prompt, system_prompt=_sys_prompt, model=_model,index=i,_round=_, system_prompt_id=sys_prompt_id_recursive)
                            else:
                                response = ask_model(_model, _sys_prompt, _user_prompt)
                                test=h.return_manager(response, user_prompt=_user_prompt, system_prompt=_sys_prompt, model=_model,index=i,_round=_, system_prompt_id=sys_prompt_id_recursive)
                    except Exception as e:
                        print(f"Error in  {_model} for test case {i} run {_} system_prompt {sys_prompt_id_recursive}: {e}")
                        t.sleep(20)
                        continue
                t.sleep(10)

extract_all()

run_sast()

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
