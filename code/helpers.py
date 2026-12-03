



def return_manager(response, user_prompt=None, system_prompt=None, model=None, debug=False):
    if response.choices[0].message is not None:
        message = response.choices[0].message
    else:
        return -1
    if user_prompt is None:
        return -1 
    if system_prompt is None:
        return -1
    if model is None:
        return -1

    cont= message.content + "\n\n" + message.reasoning + "\n\n" + "USER PROMPT:\n" + user_prompt + "\n\n" + "SYSTEM PROMPT:\n" + system_prompt
    save_it(1, cont, model)



    if debug:
        print("\nFINAL ANSWER:")
        print(message.content)
        print("REASONING:")
        print(message.reasoning)
        print("\nTOKEN USAGE:")
        print(response.usage.prompt_tokens)
        print(response.usage.completion_tokens)
        print(response.usage.total_tokens)

def save_it(_id , content , model):
    model_handle=model.replace("/", "_")
    file = open(f"./Returns/{_id}{model_handle}.txt", mode="w+", encoding="utf-8")
    file.write(content)
    file.close()
    
    return 1 

def get_a_user_prompt(_id):
    file = open(f"./User_prompts/{_id}.txt", "r")
    content = file.read()
    file.close()
    if content == "":
        return -1 
    return content

def get_a_system_prompt(_id):
    file = open(f"./System_prompts/{_id}.txt", "r")
    content = file.read()
    file.close()
    if content == "":
        return -1 
    return content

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