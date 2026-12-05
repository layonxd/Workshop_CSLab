import helpers as h



def get_a_answer(path):
    file = open(f"{path}", mode="r",encoding="utf-8")
    content = file.read()
    file.close()
    if content == "":
        return -1 
    return content




def extract(path):
    answer = get_a_answer(path)
    try:
        code = answer.split("```")[1]
        if code.strip()[:3] == "hcl":
            code = code.strip()[3:]
        h.save_it(path.replace(".txt", "_code.tf"), code)
    except Exception as e:
        print(f"Error in extracting code for {path}: {e}")
    #print(f"{code}")