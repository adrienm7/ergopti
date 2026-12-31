"""The few operations of torch the trainer of the next word asks for, on lists of Python.

No host of the suite has torch, which weighs a gigabyte. Each operation here does what the
real one does on the small matrices of a test; a name that is not here is an error, so the
trainer cannot begin to use another one unseen. Support of
train_next_word_model_mutation_test.py, which holds it to the real torch where it is installed.
"""

import itertools
import math
import struct
import types

FORMATS = {"float": "f", "int8": "b", "long": "q"}


def shape(values):
    """The sides of nested lists, the outermost first."""
    return [len(values), *shape(values[0])] if isinstance(values, list) else []


def flat(values):
    """Every number of nested lists, in their order."""
    return list(itertools.chain(*map(flat, values))) if isinstance(values, list) else [values]


def folded(numbers, sides):
    """Numbers as nested lists of these sides."""
    if len(sides) <= 1:
        return list(numbers)
    step = len(numbers) // sides[0]
    return [folded(numbers[i * step : (i + 1) * step], sides[1:]) for i in range(sides[0])]


def mapped(operation, one, other):
    """An operation on each pair of numbers; a shorter side is used again for each row."""
    if not isinstance(one, list) and not isinstance(other, list):
        return operation(one, other)
    if isinstance(one, list) and (
        not isinstance(other, list) or len(shape(one)) > len(shape(other))
    ):
        return [mapped(operation, row, other) for row in one]
    if not isinstance(one, list) or len(shape(one)) < len(shape(other)):
        return [mapped(operation, one, row) for row in other]
    if len(other) == 1 and len(one) > 1:
        other = other * len(one)
    if len(one) != len(other):
        raise ValueError(f"sides of {len(one)} and {len(other)}")
    return [mapped(operation, *pair) for pair in zip(one, other)]


class Tensor:
    """Nested lists of numbers, of one kind."""

    def __init__(self, values, dtype="float"):
        self.values, self.dtype = values, dtype

    def __len__(self):
        return len(self.values)

    def __getitem__(self, key):
        def taken(values, keys):
            if not keys:
                return values
            first, *rest = keys
            if first is None:
                return [taken(value, rest) for value in map(lambda one: [one], values)]
            if isinstance(first, slice):
                picked = [taken(value, rest) for value in values[first]]
                return picked
            return taken(values[first], rest)

        keys = list(key) if isinstance(key, tuple) else [key]
        if keys[-1] is None:
            return Tensor([[value] for value in self.values], self.dtype)
        found = taken(self.values, keys)
        return Tensor(found, self.dtype)

    def __setitem__(self, key, value):
        value = value.values if isinstance(value, Tensor) else value
        if isinstance(key, slice):
            value = [value] * len(self.values[key])
        self.values[key] = value

    def _with(self, operation, other):
        other = other.values if isinstance(other, Tensor) else other
        return Tensor(mapped(operation, self.values, other))

    def __add__(self, other):
        return self._with(lambda a, b: a + b, other)

    def __mul__(self, other):
        return self._with(lambda a, b: a * b, other)

    __rmul__ = __mul__

    def __truediv__(self, other):
        return self._with(lambda a, b: a / b, other)

    def __matmul__(self, other):
        if isinstance(self.values[0][0], list):
            return Tensor([(Tensor(row) @ other).values for row in self.values])
        columns = list(zip(*other.values))
        return Tensor(
            [[sum(a * b for a, b in zip(row, column)) for column in columns] for row in self.values]
        )

    def __float__(self):
        return float(self.values)

    def __gt__(self, other):
        return float(self) > float(other)

    def __lt__(self, other):
        return float(self) < float(other)

    @property
    def T(self):
        return Tensor([list(column) for column in zip(*self.values)], self.dtype)

    def size(self, side):
        return shape(self.values)[side]

    def numel(self):
        return len(flat(self.values))

    def reshape(self, *sides):
        numbers = flat(self.values)
        known = math.prod(side for side in sides if side != -1)
        whole = len(numbers) if -1 not in sides else len(numbers) // known * known
        if min(sides) < -1 or (-1 not in sides and known != whole) or whole != len(numbers):
            raise ValueError(f"{len(numbers)} numbers are no {sides}")
        return Tensor(
            folded(numbers, [len(numbers) // known if side == -1 else side for side in sides]),
            self.dtype,
        )

    view = reshape

    def clone(self):
        return Tensor(folded(flat(self.values), shape(self.values)), self.dtype)

    def detach(self):
        return self

    def sum(self):
        return Tensor(sum(flat(self.values)))

    def abs(self):
        return Tensor(folded([abs(one) for one in flat(self.values)], shape(self.values)))

    def amax(self, side):
        if side != 1:
            raise ValueError("only the rows of a matrix")
        return Tensor([max(row) for row in self.values])

    def clamp(self, min):
        return Tensor([max(one, min) for one in self.values])

    def topk(self, count):
        order = sorted(range(len(self.values)), key=lambda i: -self.values[i])[:count]
        return types.SimpleNamespace(indices=Tensor(order, "long"))

    def tolist(self):
        return self.values

    def to(self, dtype):
        return Tensor(folded([int(one) for one in flat(self.values)], shape(self.values)), dtype)

    def numpy(self):
        return self

    def astype(self, form):
        if form != "<f4":
            raise ValueError(form)
        return self

    def tobytes(self):
        numbers = flat(self.values)
        return struct.pack(f"<{len(numbers)}{FORMATS[self.dtype]}", *numbers)


def softmax(tensor, side):
    """The shares of a row of numbers."""
    if side != -1 or isinstance(tensor.values[0], list):
        raise ValueError("only one row")
    powers = [math.exp(one) for one in tensor.values]
    return Tensor([one / sum(powers) for one in powers])


def module(settings, optimizers, layers):
    """The module the trainer imports.

    settings notes what the trainer sets for every operation; optimizers and layers are
    the parts a test gives, since nothing learns here.
    """
    made = types.ModuleType("torch")
    made.Tensor, made.int8, made.long, made.__version__ = Tensor, "int8", "long", "2.0-tiny"
    made.zeros = lambda size: Tensor([0.0] * size)
    made.tensor = lambda values, dtype="long": Tensor(values, "float" if dtype is float else dtype)
    made.softmax = softmax
    made.round = lambda one: Tensor(folded(list(map(round, flat(one.values))), shape(one.values)))
    made.optim = optimizers
    made.nn = layers
    for name in ("manual_seed", "set_num_threads", "use_deterministic_algorithms"):
        setattr(made, name, lambda value, name=name: settings.append((name, value)))
    made.no_grad = lambda: Quiet(settings)
    return made


class Quiet:
    """The part of a program that learns nothing."""

    def __init__(self, settings):
        self.settings = settings

    def __enter__(self):
        self.settings.append(("no_grad", True))

    def __exit__(self, *error):
        self.settings.append(("no_grad", False))
