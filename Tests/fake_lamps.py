"""Imitation Yeelight and CozyLife lights on localhost, with the Yeelight quota and music mode."""
import json, socket, threading
Y = {"main_power": "on", "power": "on", "bright": "100", "ct": "4000", "bg_power": "off", "bg_lmode": "1",
     "bg_ct": "4000", "bg_hue": "0", "bg_sat": "0", "bg_rgb": str(0x0000FF), "bg_bright": "50", "bg_flowing": "0", "live": "0"}
C = {"1": 0, "2": 0, "3": 1000, "4": 1000, "5": 65535, "6": 65535}

def lines(s):
    b = b""
    while True:
        d = s.recv(4096)
        if not d: return
        b += d
        while b"\r\n" in b:
            l, b = b.split(b"\r\n", 1)
            yield json.loads(l)

def do(m, p):
    k = m.replace("bg_", "") if m.startswith("bg_") else m
    pre = "bg_" if m.startswith("bg_") else ""
    on = Y["bg_power" if pre else "main_power"] == "on"
    if k == "set_power": Y["bg_power" if pre else "main_power"] = p[0]
    elif k == "set_hsv":
        assert on and isinstance(p[0], int) and 0 <= p[0] <= 359 and 0 <= p[1] <= 100
        Y.update(bg_hue=str(p[0]), bg_sat=str(p[1]), bg_lmode="3")
    elif k == "set_bright": assert on and 1 <= p[0] <= 100; Y[pre + "bright"] = str(p[0])
    elif k == "set_ct_abx": assert on and 2700 <= p[0] <= 6500; Y[pre + "ct"] = str(p[0]); Y.update({"bg_lmode": "2"} if pre else {})
    elif k == "set_rgb": assert on and 1 <= p[0] <= 0xFFFFFF; Y.update(bg_rgb=str(p[0]), bg_lmode="1")
    elif k == "start_cf":
        assert on and len(p[2].split(",")) % 4 == 0
        # like the real thing may do: a finished flow is not reported in the properties
        if pre: Y["bg_flowing"] = "1" if p[0] == 0 else "0"
    elif k == "stop_cf": Y["bg_flowing"] = "0"
    else: raise AssertionError(m)

def music(host, port):
    s = socket.create_connection((host, port))
    try:
        for o in lines(s):
            print("live", o, flush=True); do(o["method"], o["params"]); Y["live"] = str(int(Y["live"]) + 1)
    except OSError: pass

def yee(s):
    n = 0
    for o in lines(s):
        n += 1; print("yee", o, flush=True)
        m, p = o["method"], o["params"]; r = {"id": o["id"], "result": ["ok"]}
        try:
            if n > 60: r = {"id": o["id"], "error": {"code": -1, "message": "client quota exceeded"}}
            elif m == "get_prop": r["result"] = [Y.get(k, "") for k in p]
            elif m == "set_music": threading.Thread(target=music, args=(p[1], p[2]), daemon=True).start()
            else: do(m, p)
        except AssertionError as e: r = {"id": o["id"], "error": {"code": -1, "message": "bad " + str(e)}}
        msg = json.dumps({"method": "props", "params": {"x": "1"}}) + "\r\n" + json.dumps(r) + "\r\n"
        s.sendall(msg[:20].encode()); s.sendall(msg[20:].encode())

def cozy(s):
    for o in lines(s):
        print("cozy", o, flush=True); msg = {}
        if o["cmd"] == 0: msg = {"did": "629168597cb94c4c1d8f", "dtp": "01", "pid": "e2s64v", "sv": "1.1"}
        if o["cmd"] == 2: msg = {"attr": [1, 2, 3, 4, 5, 6], "data": C}
        if o["cmd"] == 3:
            assert sorted(map(str, o["msg"]["attr"])) == sorted(o["msg"]["data"]); C.update(o["msg"]["data"]); msg = o["msg"]
        s.sendall((json.dumps({"cmd": 10, "pv": 0, "sn": "1", "msg": {"data": C}}) + "\r\n").encode())
        s.sendall((json.dumps({"cmd": o["cmd"], "pv": 0, "sn": o["sn"], "msg": msg, "res": 0}) + "\r\n").encode())

def serve(port, f):
    l = socket.create_server(("127.0.0.1", port))
    while True: threading.Thread(target=f, args=(l.accept()[0],), daemon=True).start()
threading.Thread(target=serve, args=(55443, yee), daemon=True).start()
serve(5555, cozy)
