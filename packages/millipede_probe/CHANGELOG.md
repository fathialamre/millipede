# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.3.0] - 2026-07-15

- First pub.dev release.
- No probe API changes; version bumped in lockstep with the toolchain.

## [0.2.0] - 2026-07-15

Version bump in lockstep.

## [0.1.0] - 2026-07-15

### Added

- Initial release: `MilliProbe.install()` (release no-op)
- `MilliProbe.routeObserver` for route tracking
- `MilliLog` structured app logging (info, warn, error levels)
- Denoised element snapshots with ~15–25 labeled elements per screen
- Real pointer-event gestures (tap, type, drag-scroll)
- Network capture: method, URL, status, duration for `dart:io` `HttpClient` traffic (covers `http` and Dio)
- Route settling and `wait_for_route` support
- PNG screenshot capture from root repaint boundary
- VM service extension registration (`ext.millipede.*`)
