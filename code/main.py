from ast import If

import secrets_local
import helpers as h
from groq import Groq
import time as t 
import code_extraction as ce
import os

KEY=secrets_local.get_key()


client = Groq(
    api_key=KEY
)


MODELS=["openai/gpt-oss-120b", "openai/gpt-oss-20b","qwen/qwen3.8-27b"]
NUMBER_OF_TEST_CASES=1
NUMBER_OF_TRIALS=1
RUN_AND_TEST=True
MOCK_LIST=['./Returns/1openai_gpt-oss-120b.txt', './Returns/1openai_gpt-oss-20b.txt']
GOT_TESTS=[]


di="C:\\Users\\PC\\Desktop\\Workshop\\Workshop_CSLab\\Returns"
trivy_di="C:\\Users\\PC\\Desktop\\Workshop\\Workshop_CSLab\\Trivy_Reports"
checkov_di = "C:\\Users\\PC\\Desktop\\Workshop\\Workshop_CSLab\\Checkov_Reports"
kics_di = "C:\\Users\\PC\\Desktop\\Workshop\\Workshop_CSLab\\Kics_Reports"

def ask_model(_model, _sys_prompt, _user_prompt):
    response = client.chat.completions.create(
            model=_model,
            messages=[
                {"role": "system", "content": _sys_prompt},
                {"role": "user", "content": _user_prompt}
            ],
            temperature=0.2,
            top_p=1,
            max_completion_tokens=6000,
            reasoning_effort="medium",
            include_reasoning=True,
            stream=False
        )
    return response

if RUN_AND_TEST:
    for i in range(1, NUMBER_OF_TEST_CASES + 1):
        for _model in MODELS:
            _sys_prompt = h.get_a_system_prompt(1)#if more than 1 system prompt is needed, change the 1 to i/j
            _user_prompt = h.get_a_user_prompt(i)
            for _ in range(NUMBER_OF_TRIALS):
                try:
                    response = ask_model(_model, _sys_prompt, _user_prompt)
                    test=h.return_manager(response, user_prompt=_user_prompt, system_prompt=_sys_prompt, model=_model,index=i)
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



for d in (trivy_di, checkov_di, kics_di):
    os.makedirs(d, exist_ok=True)

for name in os.listdir("returns"):
    
    if name.endswith("_code.tf"):
        #print(name)
        os.system(f'trivy config --format json --output "{trivy_di}\\{name[:-3]}.json" "{di}\\{name}"')


        os.system(f'checkov -f "{di}\\{name}" --framework terraform -o json > "{checkov_di}\\{name[:-3]}.json"')

  
        os.system(
            f'docker run --rm '
            f'-v "{di}:/in" -v "{kics_di}:/out" '
            f'checkmarx/kics:latest scan -p "/in/{name}" '
            f'--report-formats json -o /out --output-name "{name[:-3]}"'
        )