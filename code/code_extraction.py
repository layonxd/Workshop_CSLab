import helpers as h



def get_a_answer(path):
    file = open(f"{path}", "r")
    content = file.read()
    file.close()
    if content == "":
        return -1 
    print(f"{content}")
    return content




def extract(path):
    answer = get_a_answer(path)
    code = answer.split("```")[1]
    if code.strip()[:3] == "hcl":
        code = code.strip()[3:]
    h.save_it(path.replace(".txt", "_code.txt"), code)
    print(f"{code}")