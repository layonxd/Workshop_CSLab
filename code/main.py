import secrets_local
import helpers as h
from groq import Groq
import time as t 

KEY=secrets_local.get_key()


client = Groq(
    api_key=KEY
)


MODELS=["openai/gpt-oss-120b", "openai/gpt-oss-20b","qwen/qwen3.8-27b"]
NUMBER_OF_TEST_CASES=6
NUMBER_OF_TRIALS=1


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

for i in range(1, NUMBER_OF_TEST_CASES + 1):
    for _model in MODELS:
        _sys_prompt = h.get_a_system_prompt(1)#if more than 1 system prompt is needed, change the 1 to i/j
        _user_prompt = h.get_a_user_prompt(i)
        for _ in range(NUMBER_OF_TRIALS):
            response = ask_model(_model, _sys_prompt, _user_prompt)
            h.return_manager(response, user_prompt=_user_prompt, system_prompt=_sys_prompt, model=_model,index=i)
            t.sleep(60)