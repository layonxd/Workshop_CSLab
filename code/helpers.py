import os 



def return_manager(response, user_prompt=None, system_prompt=None, model=None, debug=False,index=None, _round=None, system_prompt_id=None):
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
    if _round is None:
        return -1
    if system_prompt_id is None:
        return -1

    cont= message.content + "\n\n" + message.reasoning + "\n\n" + "USER PROMPT:\n" + user_prompt + "\n\n" + "SYSTEM PROMPT:\n" + system_prompt
    save_path = make_save_path(index, model, _round, system_prompt_id)
    save_it(save_path, cont)
    return save_path



def greturn_manager(response, user_prompt=None, system_prompt=None, model=None, debug=False,index=None, _round=None, system_prompt_id=None):

    if user_prompt is None:
        return -1 
    if system_prompt is None:
        return -1
    if model is None:
        return -1
    if _round is None:
        return -1
    if system_prompt_id is None:
        return -1

    #cont= message.content + "\n\n" + message.reasoning + "\n\n" + "USER PROMPT:\n" + user_prompt + "\n\n" + "SYSTEM PROMPT:\n" + system_prompt
    save_path = make_save_path(index, model, _round, system_prompt_id)
    save_it(save_path, response.text)
    return save_path

def is_empty(user_prompt=None, system_prompt=None, model=None, debug=False,index=None, _round=None, system_prompt_id=None):


    if model is None:
        return -1
    if _round is None:
        return -1
    if system_prompt_id is None:
        return -1

    
    save_path = make_save_path(index, model, _round, system_prompt_id)
    print(f"cheking {save_path}")
    if os.path.exists(save_path):
        print("theres")
        return False
    else:
        print("empty")
        return True


def make_save_path_code(_id, model, _round, sys_prompt):
    model_handle=model.replace("/", "_")
    return f"./Returns/{_id}{model_handle}{_round}{sys_prompt}_code.tf"

def make_save_path(_id, model, _round, sys_prompt):
    model_handle=model.replace("/", "_")
    return f"./Returns/{_id}{model_handle}{_round}{sys_prompt}.txt"

def save_it( path , content ):
    file = open(path, mode="w+", encoding="utf-8")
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

