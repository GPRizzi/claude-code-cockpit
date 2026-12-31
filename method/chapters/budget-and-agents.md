# Budget and agents

**Ration.** Per day: (100 - used%) / days to reset. Check it before each stage, not only at the end. `tools/budget-ration` computes it.

| Last 24 hours | Behaviour |
|---|---|
| within the ration | work normally |
| somewhat over | one agent at a time, targeted commands |
| far over | plan, read little, postpone heavy runs |

**Exceptions** name the project, a ceiling, the number of agents and an expiry: "up to 60% of the week, two agents, until 7 am". At the ceiling you stop using the exception; at expiry the normal ration returns. Only the human grants them.

**Choosing a model.** Mechanical work (count, extract, rename, convert): the cheapest. Ordinary code, tests, research: a mid-tier model. Architecture, diagnosis, security and review: the strongest. A cheaper model writes, a stronger one checks.

**Delegating.** Each agent gets a full brief and a narrow scope. Do not delegate what takes a handful of commands. Do not repeat work you delegated. Do not predict a result that has not arrived.

**Estimates** are in agent hours and budget points, not human days.

**Questions do not block.** Write the question down with the options and your recommendation, continue with something else, send questions in batches.
