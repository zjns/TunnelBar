"""Isolated integration test. All temporary ports bind only to 127.0.0.1."""
import os, pathlib, socket, subprocess, tempfile, threading, time
root = pathlib.Path(__file__).resolve().parents[1]
os.chdir(root)
def serve(sock):
    while True:
        conn, _ = sock.accept()
        with conn:
            conn.sendall(str(sock.getsockname()[1]).encode())

with tempfile.TemporaryDirectory(prefix='tunnelbar-') as d:
    binary = d+'/test'
    subprocess.run(['swiftc','-swift-version','5','Sources/Tunnel.swift','Sources/Session.swift','Sources/Passwords.swift','Tests/main.swift','-o',binary],check=True)
    for key in ['client','host']:
        subprocess.run(['ssh-keygen','-q','-t','ed25519','-N','','-f',d+'/'+key],check=True)
    sockets = [socket.socket() for _ in range(7)]
    for s in sockets: s.bind(('127.0.0.1',0))
    ports = [str(s.getsockname()[1]) for s in sockets]
    for s in sockets[4:]:
        s.listen()
        threading.Thread(target=serve,args=(s,),daemon=True).start()
    pathlib.Path(d+'/hosts').write_text('[127.0.0.1]:'+ports[0]+' '+pathlib.Path(d+'/host.pub').read_text())
    conf = pathlib.Path(d+'/sshd_config')
    conf.write_text(f"""ListenAddress 127.0.0.1
Port {ports[0]}
HostKey {d}/host
PidFile {d}/pid
AuthorizedKeysFile {d}/client.pub
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
AllowTcpForwarding remote
MaxSessions 0
""")
    for s in sockets[:4]: s.close()
    with subprocess.Popen(['/usr/sbin/sshd','-D','-e','-f',str(conf)]) as daemon:
        try:
            time.sleep(.35)
            subprocess.run([binary,d,*ports],timeout=30,check=True)
        finally:
            daemon.terminate()
