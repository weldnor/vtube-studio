import time

import pytest
from vtube_protocol import prefer_low_latency

# The output polls every millisecond and has a tolerance of 10 ms at 30 FPS.
MAX_OVERSLEEP_S = 0.005


@pytest.fixture(scope="session", autouse=True)
def low_latency() -> None:
    """The tests pace their fake cameras and Godot on this thread, as the real programs do."""
    prefer_low_latency()


@pytest.fixture(scope="session")
def oversleep(low_latency: None) -> float:
    """How late sleep() wakes up here, the 95th percentile in seconds."""
    late = []
    for _ in range(200):
        started = time.perf_counter()
        time.sleep(0.001)
        late.append(time.perf_counter() - started - 0.001)
    return sorted(late)[int(len(late) * 0.95)]


@pytest.fixture
def precise_timers(oversleep: float) -> None:
    """For tests of real-time behaviour, which mean nothing on an overloaded virtual machine."""
    if oversleep > MAX_OVERSLEEP_S:
        pytest.skip(f"timers are {oversleep * 1000:.1f} ms late on this machine")
