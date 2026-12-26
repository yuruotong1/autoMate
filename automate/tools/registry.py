"""Tool registry retained from autoMate 4.6.0, without the legacy executors."""
from __future__ import annotations

import inspect
from dataclasses import dataclass, field
from typing import Any, Callable


@dataclass
class Tool:
    name: str
    description: str
    parameters: dict[str, Any]
    handler: Callable[..., Any]
    category: str = "general"          # 'system' | 'browser' | 'desktop' | 'integration' | ...
    requires: list[str] = field(default_factory=list)  # connection ids needed
    danger: str = "low"                # 'low' | 'medium' | 'high' (UI hint)
    tier: str = "free"                 # 'free' | 'pro' — pro tools require a logged-in cloud session

    def call(self, args: dict[str, Any]) -> Any:
        sig = inspect.signature(self.handler)
        accepted = {k: v for k, v in args.items() if k in sig.parameters}
        return self.handler(**accepted)


class ToolRegistry:
    def __init__(self) -> None:
        self._tools: dict[str, Tool] = {}

    def register(self, tool: Tool) -> None:
        if tool.name in self._tools:
            raise ValueError(f"Tool '{tool.name}' already registered")
        self._tools[tool.name] = tool

    def add(self, *, name: str, description: str, parameters: dict | None = None,
            category: str = "general", requires: list[str] | None = None,
            danger: str = "low") -> Callable[[Callable], Callable]:
        """Decorator form. Use for ad-hoc registrations."""
        def deco(fn: Callable) -> Callable:
            self.register(Tool(
                name=name,
                description=description,
                parameters=parameters or {"type": "object", "properties": {}},
                handler=fn,
                category=category,
                requires=requires or [],
                danger=danger,
            ))
            return fn
        return deco

    def get(self, name: str) -> Tool | None:
        return self._tools.get(name)

    def all(self) -> list[Tool]:
        return list(self._tools.values())

    def by_category(self) -> dict[str, list[Tool]]:
        out: dict[str, list[Tool]] = {}
        for t in self._tools.values():
            out.setdefault(t.category, []).append(t)
        return out


def build_default_registry() -> ToolRegistry:
    from .workflows import inspect_text

    registry = ToolRegistry()
    registry.register(Tool(
        name="workflow.inspect",
        category="workflow",
        description="Check supplied text against the bundled desktop sample workflows.",
        parameters={"type": "object", "properties": {"text": {"type": "string", "maxLength": 80000}},
                    "required": ["text"]},
        handler=inspect_text,
    ))
    return registry
