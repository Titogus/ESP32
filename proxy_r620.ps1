$code = @'
using System;
using System.Net;
using System.Net.Sockets;
using System.Threading;

public static class TcpProxyR620
{
    public static void Start(string listenIp, int listenPort, string targetIp, int targetPort)
    {
        var listener = new TcpListener(IPAddress.Parse(listenIp), listenPort);
        listener.Start();
        Console.WriteLine("Proxy R620 escuchando en " + listenIp + ":" + listenPort);
        while (true)
        {
            TcpClient client = listener.AcceptTcpClient();
            Thread t = new Thread(() => Handle(client, targetIp, targetPort));
            t.IsBackground = true;
            t.Start();
        }
    }

    private static void Handle(TcpClient client, string targetIp, int targetPort)
    {
        try
        {
            using (var upstream = new TcpClient(targetIp, targetPort))
            {
                var a = client.GetStream();
                var b = upstream.GetStream();
                var t1 = new Thread(() => Pump(a, b));
                t1.IsBackground = true;
                t1.Start();
                Pump(b, a);
                t1.Join(5000);
            }
        }
        catch { }
        finally { try { client.Close(); } catch { } }
    }

    private static void Pump(NetworkStream src, NetworkStream dst)
    {
        byte[] buf = new byte[16384];
        try
        {
            int n;
            while ((n = src.Read(buf, 0, buf.Length)) > 0)
            {
                dst.Write(buf, 0, n);
                dst.Flush();
            }
        }
        catch { }
    }
}
'@
Add-Type -TypeDefinition $code
[TcpProxyR620]::Start('192.168.1.20', 8766, '192.168.2.205', 8006)
