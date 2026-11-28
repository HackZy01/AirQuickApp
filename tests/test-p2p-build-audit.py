#!/usr/bin/env python3
"""Check that the P2P graph audit accepts a complete graph and rejects gaps."""
import pathlib
import subprocess
import tempfile

root = pathlib.Path(__file__).resolve().parents[1]
audit = root / 'scripts/audit-p2p-build-flags.py'
cflags = '-DAQ_INGRESS_GATE_EXPERIMENT=1 -DAQ_P2P_GRAPH_READY=1'
importer = '-Xcc -DAQ_INGRESS_GATE_EXPERIMENT=1 -Xcc -DAQ_P2P_GRAPH_READY=1'
swift_flags = '-D AIRQUICK_APP_PUBLIC_TRANSPORT -D AIRQUICK_P2P_TRANSPORT -D AIRQUICK_P2P_SDK_GATE -D AIRQUICK_P2P_PUBLISH_ACK -D AIRQUICK_P2P_EPOCH_OPERATIONS'
with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    intermediate = root / 'Build/Intermediates.noindex'
    files = []
    for target in ('NearbyCommon-t.build', 'NearbyCoreAdapter-t.build'):
        path = intermediate / target / 'example-common-args.resp'
        path.parent.mkdir(parents=True)
        path.write_text(cflags)
        files.append(path)
    log = root / 'build.log'
    log.write_text(f'swiftc -module-name AirQuickApp {importer} {swift_flags}\nswiftc -module-name NearbyConnections {importer}\n')
    def run():
        return subprocess.run(['python3', str(audit), str(root), str(log)], capture_output=True).returncode
    assert run() == 0
    external = intermediate / 'abseil-t.build' / 'example-common-args.resp'
    external.parent.mkdir()
    external.write_text('-DABSL_OPTION_USE_STD_STRING_VIEW=1')
    assert run() == 0
    external.write_text('-DAQ_CONTROL_TEST_HOOKS=1')
    assert run() != 0
    external.write_text('')
    optional = intermediate / 'NearbyConnectionsC-t.build' / 'example-common-args.resp'
    optional.parent.mkdir()
    optional.write_text('')
    assert run() != 0
    optional.write_text(cflags)
    assert run() == 0
    files[0].write_text('-DAQ_INGRESS_GATE_EXPERIMENT=1')
    assert run() != 0
    files[0].write_text(cflags + ' -DAQ_CONTROL_TEST_HOOKS=1')
    assert run() != 0
    files[0].write_text(cflags)
    files[1].unlink()
    assert run() != 0
    files[1].write_text(cflags)
    log.write_text(log.read_text().replace('-D AIRQUICK_APP_PUBLIC_TRANSPORT ', ''))
    assert run() != 0
print('P2P app audit: complete and missing-flag fixtures passed')
