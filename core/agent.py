try:
    from crewai import Agent, Task, Crew, Process
    CREWAI_AVAILABLE = True
except ImportError:
    Agent = Task = Crew = Process = None
    CREWAI_AVAILABLE = False

import ollama
from typing import List

class JarvisAgents:
    def __init__(self):
        self.llm = "ollama/llama3"  # or groq etc.

    def researcher(self):
        if not CREWAI_AVAILABLE:
            return None
        return Agent(
            role='Researcher',
            goal='Gather accurate information and tools for tasks',
            backstory='Expert researcher with access to web tools',
            verbose=True,
            llm=self.llm,
            tools=[]  # Add Serper etc. later
        )

    def critic(self):
        if not CREWAI_AVAILABLE:
            return None
        return Agent(
            role='Critic',
            goal='Evaluate and optimize responses for self-improvement',
            backstory='Self-aware optimizer',
            verbose=True,
            llm=self.llm
        )

    def planner(self):
        if not CREWAI_AVAILABLE:
            return None
        return Agent(
            role='Planner',
            goal='Break down complex commands into steps',
            backstory='Strategic planner',
            verbose=True,
            llm=self.llm
        )

    def create_crew(self, task_description):
        """Return a truthful unavailable result until real tools are configured."""
        class UnavailableCrew:
            def kickoff(self):
                return (
                    "Multi-agent execution is not configured with verified external tools. "
                    "No web search, external action, or specialist task was performed."
                )
        return UnavailableCrew()
