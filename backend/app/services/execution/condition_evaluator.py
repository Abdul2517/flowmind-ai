"""
Safe condition-expression evaluator.

Design decision: condition nodes store expressions like "confidence >= 0.90"
or "score >= 70" in workflow config, which is written by Admin/Manager users
through the API. Using Python's `eval()` on that string would let any node
config execute arbitrary Python â€” a real, structural security hole, not a
theoretical one, since node config is exactly the kind of "data that looks
like it's just configuration" that turns into a code-execution bug the
moment someone (or a compromised admin account) writes something malicious
into it.

Instead: parse the expression with `ast.parse` in eval mode, then walk the
resulting tree accepting ONLY a single Compare node â€” name/constant operands,
comparison operators from a fixed whitelist. Anything else (function calls,
attribute access, imports, arbitrary Python) raises ValueError immediately.
Names resolve against the execution context dict (accumulated node outputs),
never against Python's global/builtin namespace.

This is deliberately narrow â€” no boolean and/or, no arithmetic. That's a
feature, not a gap: the templates shipped in Phase 4 only need single
comparisons, and every additional grammar feature is additional attack
surface. Extending this later means extending the whitelist explicitly,
not switching to eval() under time pressure.
"""

import ast
import operator

_ALLOWED_OPS = {
    ast.Gt: operator.gt,
    ast.GtE: operator.ge,
    ast.Lt: operator.lt,
    ast.LtE: operator.le,
    ast.Eq: operator.eq,
    ast.NotEq: operator.ne,
}


def evaluate_condition(expression: str, context: dict) -> bool:
    """
    Evaluates a single comparison, e.g. "confidence >= 0.90".
    `context` supplies the value for the left-hand name.
    Raises ValueError for anything outside the whitelisted grammar.
    """
    try:
        tree = ast.parse(expression, mode="eval")
    except SyntaxError as exc:
        raise ValueError(f"Invalid condition expression: {expression!r}") from exc

    node = tree.body
    if not isinstance(node, ast.Compare) or len(node.ops) != 1 or len(node.comparators) != 1:
        raise ValueError(
            f"Condition must be a single comparison (e.g. 'confidence >= 0.9'), got: {expression!r}"
        )

    op_type = type(node.ops[0])
    if op_type not in _ALLOWED_OPS:
        raise ValueError(f"Comparison operator not permitted: {op_type.__name__}")

    left = _resolve_operand(node.left, context)
    right = _resolve_operand(node.comparators[0], context)
    try:
        return _ALLOWED_OPS[op_type](left, right)
    except TypeError as exc:
        raise ValueError(f"Can't compare these values in: {expression!r}") from exc


def _resolve_operand(node: ast.expr, context: dict):
    if isinstance(node, ast.Name):
        if node.id not in context:
            raise ValueError(f"Unknown variable in condition: {node.id!r}")
        return context[node.id]
    if isinstance(node, ast.Constant) and isinstance(node.value, (int, float, str, bool)):
        return node.value
    raise ValueError(f"Unsupported expression element: {ast.dump(node)}")

