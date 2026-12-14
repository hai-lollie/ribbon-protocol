### Selection and launch

The architect resolves two eligible families against the harness's available, approved models:
OpenAI GPT Sol 6.1 or newer, and Moonshot Kimi K3.1 or newer at high effort. Sol uses xhigh, or high
when xhigh is unavailable. A model alias alone is not proof of its version. When both families
are eligible, the architect makes an equal-chance coin-flip selection and records the result.
When only one is eligible, it selects that family and records why the other is unavailable.
With neither, it stops and asks the senior architect; it never silently lowers the minimum.
Each run makes a new selection and starts a fresh session; no session of an earlier run continues.

When Herdr is installed, the architect launches the engineer in a new tab in the current workspace,
without taking focus, under the Herdr overlay. If Herdr is installed but the session is not
Herdr-managed, the architect stops and asks how to proceed. Only when Herdr is absent from the
system may it use a report-writing subagent instead. This narrow fallback permits only the assigned
security report and evidence, not hidden coding or design authorship. Both routes enforce the same
access boundaries, exact-model verification and approved-provider policy. No live attack, load test,
credential access, configuration change or remote mutation is authorized by a design-review assignment.

