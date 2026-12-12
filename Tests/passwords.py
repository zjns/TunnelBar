"""Optional test using asyncssh, a random loopback identity and a temporary Keychain item."""
import asyncio, asyncssh, pathlib, secrets, socket, subprocess, tempfile, os
os.chdir(pathlib.Path(__file__).resolve().parents[1])
secret = secrets.token_hex(24)

class TestSSH(asyncssh.SSHServer):
    def password_auth_supported(self):
        return True

    def validate_password(self, username, password):
        valid = username.startswith('test-') and secrets.compare_digest(password, secret)
        if valid and username == 'test-askpass':
            authenticated.set()
        return valid

    def server_requested(self, listen_host, listen_port):
        return listen_host == '127.0.0.1' and listen_port == forward_port

async def main(d):
    global forward_port, authenticated
    authenticated = asyncio.Event()
    with socket.socket() as sock:
        sock.bind(('127.0.0.1',0))
        forward_port = sock.getsockname()[1]
    key = asyncssh.generate_private_key('ssh-ed25519')
    async with await asyncssh.listen('127.0.0.1',0,server_factory=TestSSH,server_host_keys=[key],kbdint_auth=False) as server:
        port = server.get_port()
        hosts = d+'/hosts'
        pathlib.Path(hosts).write_bytes(f'[127.0.0.1]:{port} '.encode()+key.export_public_key())
        # Verify the built askpass helper, including the macOS OpenSSH prompt format.
        helper = pathlib.Path('build/TunnelBar.app/Contents/MacOS/TunnelBar').resolve()
        if helper.is_file():
            parent, child = socket.socketpair()
        with parent, child:
                parent.setblocking(False)
                env = dict(os.environ, SSH_ASKPASS=str(helper), SSH_ASKPASS_REQUIRE='force',
                           TUNNELBAR_ASKPASS='1', LC_ALL='C')
                ssh = await asyncio.create_subprocess_exec(
                    '/usr/bin/ssh','-F','/dev/null','-NT','-p',str(port),
                    '-o','StrictHostKeyChecking=yes','-o','UserKnownHostsFile='+hosts,
                    '-o','PreferredAuthentications=password','-o','NumberOfPasswordPrompts=1',
                    '-l','test-askpass','127.0.0.1',env=env,stdin=child,stderr=asyncio.subprocess.DEVNULL)
                child.close()
                try:
                    loop = asyncio.get_running_loop()
                    request = await asyncio.wait_for(loop.sock_recv(parent,1),timeout=5)
                    assert request == bytes([1])
                    await loop.sock_sendall(parent,(secret+'\n').encode())
                    await asyncio.wait_for(authenticated.wait(),timeout=5)
                    print('Built SSH_ASKPASS helper authenticated against test server')
                finally:
                    if ssh.returncode is None:
                        ssh.terminate()
                    await ssh.wait()
        proc = await asyncio.create_subprocess_exec(d+'/test','--test-passwords',str(port),hosts,key.get_fingerprint(),str(forward_port),stdin=asyncio.subprocess.PIPE)
        await asyncio.wait_for(proc.communicate((secret+'\n').encode()),timeout=45)
        assert proc.returncode == 0

with tempfile.TemporaryDirectory(prefix='test-tunnelbar-') as d:
    subprocess.run(['swiftc','-swift-version','5','Sources/Tunnel.swift','Sources/Session.swift','Sources/Passwords.swift','Tests/main.swift','-o',d+'/test'],check=True)
    asyncio.run(main(d))
