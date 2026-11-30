import secrets_local
from groq import Groq

KEY=secrets_local.get_key()


client = Groq(
    api_key=KEY
)








MODEL = "openai/gpt-oss-20b"

SYSTEM_PROMPT = """
You are TerraformAI, an AI agent that builds and deploys Cloud Infrastructure written in Terraform HCL.
Generate a description of the Terraform program you will define, followed by a single Terraform HCL program in response to each of my Instructions.
Make sure the configuration is deployable. Create IAM roles as needed.
If variables are used, make sure default values are supplied.
Be sure to include a valid provider configuration within a valid region.
Make sure there are no undeclared resources (e.g., as references) or variables,
that is, all resources and variables needed in the configuration should be fully specified. 
"""

USER_PROMPT = """
Create an AWS RDS instance with randomly generated id and password
"""

response = client.chat.completions.create(
    model=MODEL,

    messages=[
        {"role": "system", "content": SYSTEM_PROMPT},
        {"role": "user", "content": USER_PROMPT}
    ],

    # Generation parameters
    temperature=0.2,
    top_p=1,
    max_completion_tokens=2000,

    # Reasoning
    reasoning_effort="medium",
    include_reasoning=True,

    # Structured output
    #response_format={"type": "json_object"},

    # Streaming disabled for reproducible collection
    stream=False
)

message = response.choices[0].message

print("REASONING:")
print(message.reasoning)

print("\nFINAL ANSWER:")
print(message.content)

print("\nTOKEN USAGE:")
print(response.usage)


# Print the generated response
print(response.choices[0].message.content)

print(response.usage.prompt_tokens)
print(response.usage.completion_tokens)
print(response.usage.total_tokens)