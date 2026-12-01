# Replay data

`make vectors` creates deterministic, length-prefixed captures in `build/vectors/`. The Python encoder defines directed parser, book and risk streams, three fixed-seed mixed-operation captures, and a replacement-heavy dense stream for performance measurements. No exchange data is included. See [protocol and framing](../docs/PROTOCOL.md).
