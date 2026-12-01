# Working in FPGA Market Data Processing Engine

- Keep execution offline. Synthetic ITCH fixtures and local simulated order records are sufficient for regression and performance work.
- Start with `make lint test`. Use `JOBS=2` or lower when sharing the workstation.
- Keep the C++ oracle structurally independent of the RTL. Extend directed fixtures when changing protocol interpretation, depth limits, configuration sampling, or handshake behavior.
- Run `make benchmark`, `make pnr`, then `make results` when changing performance or FPGA claims.
- Keep generated netlists, large traces, packages, and raw captures in ignored build directories. Commit compact evidence and generated portfolio visuals when refreshing the measured baseline.
- Attribute agent-generated work accurately. Keep local simulation, measured CPU time, mapped resource estimates, and implementation timing estimates distinct.
