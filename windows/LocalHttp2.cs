// 用明文 HTTP/2 向本机的 Antigravity 发一个请求，拿回正文。只管这一件事。
//
// 为什么自己写：Antigravity 的明文端口只收 HTTP/2，.NET Framework 不支持，Windows 自带的 curl 也不支持
//（报错 “the installed libcurl version does not support this”，见 ISSUES.md 的 #2、#3）。
// 只写了用得到的部分：一个连接只发一个请求；请求头不压缩；回复头只看状态码，其他跳过。
// 照着 RFC 9113（HTTP/2）和 RFC 7541（头的编码）写的。只用 C# 5 语法，系统自带的 csc 只支持到这里。

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net.Sockets;
using System.Text;

namespace AgentWidget
{
    static class LocalHttp2
    {
        const string Preface = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";   // 每个 HTTP/2 连接都要先说这句
        const int FrameHeaderSize = 9;
        const int MaxFrameSize = 16384;        // 协议规定的默认上限，我们没有要求更大的
        const int MaxBodySize = 1024 * 1024;   // 额度数据只有几 KB，超过这么多一定不对
        const int StreamId = 1;                // 一个连接只发一个请求，编号固定是 1

        // 一帧（frame）是 HTTP/2 传东西的最小单位
        const int Data = 0, Headers = 1, Reset = 3, Settings = 4, Ping = 6, GoAway = 7, WindowUpdate = 8;
        const int EndStream = 0x1, Ack = 0x1, EndHeaders = 0x4, Padded = 0x8, HasPriority = 0x20;

        const int PriorityFieldSize = 5;

        const int SettingEnablePush = 2, SettingInitialWindow = 4;

        class Http2Exception : Exception
        {
            public Http2Exception(string message) : base(message) { }
        }

        class Frame
        {
            public int Type;
            public int Flags;
            public int Stream;
            public byte[] Payload;

            public bool Has(int flag) { return (Flags & flag) != 0; }
        }

        // 成功返回正文；失败返回 null，reason 里写原因。timeoutMs 管整个过程，对方一点一点地回也不会拖过去
        public static string Post(int port, string path, Dictionary<string, string> headers, string body, int timeoutMs, out string reason)
        {
            reason = null;
            var clock = Stopwatch.StartNew();
            try
            {
                using (var tcp = new TcpClient())
                {
                    var connecting = tcp.BeginConnect("127.0.0.1", port, null, null);
                    if (!connecting.AsyncWaitHandle.WaitOne(timeoutMs)) throw new TimeoutException();
                    tcp.EndConnect(connecting);
                    using (var stream = tcp.GetStream())
                    {
                        stream.WriteTimeout = timeoutMs;
                        Send(stream, port, path, headers, Encoding.UTF8.GetBytes(body));
                        return Receive(stream, () => timeoutMs - (int)clock.ElapsedMilliseconds);
                    }
                }
            }
            catch (TimeoutException) { reason = I18n.L("超时，没有等到回复", "timed out waiting for a reply"); }
            catch (Http2Exception e) { reason = e.Message; }
            catch (SocketException e) { reason = e.Message; }
            catch (IOException e) { reason = e.Message; }
            return null;
        }

        // ---------------- 发 ----------------

        static void Send(Stream stream, int port, string path, Dictionary<string, string> headers, byte[] body)
        {
            var settings = new MemoryStream();
            WriteSetting(settings, SettingEnablePush, 0);
            WriteSetting(settings, SettingInitialWindow, MaxBodySize);

            var block = new MemoryStream();
            block.WriteByte(0x83);   // :method: POST，常用的头在协议里有固定编号，下同
            block.WriteByte(0x86);   // :scheme: http
            block.WriteByte(0x04);   // :path，值自己写
            WriteString(block, path);
            block.WriteByte(0x01);   // :authority，值自己写
            WriteString(block, "127.0.0.1:" + port);
            foreach (var header in headers)
            {
                block.WriteByte(0x10);   // 名字和值都自己写，并且告诉对方不要记住它（里面有令牌）
                WriteString(block, header.Key.ToLowerInvariant());   // HTTP/2 规定名字必须小写
                WriteString(block, header.Value);
            }

            // 攒在一起一次发完，少几次来回
            var request = new MemoryStream();
            var preface = Encoding.ASCII.GetBytes(Preface);
            request.Write(preface, 0, preface.Length);
            WriteFrame(request, Settings, 0, 0, settings.ToArray());
            WriteFrame(request, WindowUpdate, 0, 0, BigEndian(MaxBodySize));   // 整个连接的额度要单独放宽，不然收满 64 KB 就停了
            WriteFrame(request, Headers, EndHeaders, StreamId, block.ToArray());
            WriteFrame(request, Data, EndStream, StreamId, body);
            var bytes = request.ToArray();
            stream.Write(bytes, 0, bytes.Length);
        }

        static void WriteFrame(Stream stream, int type, int flags, int streamId, byte[] payload)
        {
            var frame = new byte[FrameHeaderSize + payload.Length];
            frame[0] = (byte)(payload.Length >> 16);
            frame[1] = (byte)(payload.Length >> 8);
            frame[2] = (byte)payload.Length;
            frame[3] = (byte)type;
            frame[4] = (byte)flags;
            BigEndian(streamId).CopyTo(frame, 5);
            payload.CopyTo(frame, FrameHeaderSize);
            stream.Write(frame, 0, frame.Length);   // 一次写完，不要拆成两个小包
        }

        static void WriteSetting(Stream stream, int id, int value)
        {
            stream.WriteByte((byte)(id >> 8));
            stream.WriteByte((byte)id);
            stream.Write(BigEndian(value), 0, 4);
        }

        // 先写长度再写内容。长度小于 127 占一个字节，更长的按 7 位一组接着写
        static void WriteString(Stream stream, string text)
        {
            var bytes = Encoding.UTF8.GetBytes(text);
            int length = bytes.Length;
            if (length < 127) stream.WriteByte((byte)length);
            else
            {
                stream.WriteByte(127);
                length -= 127;
                while (length >= 128) { stream.WriteByte((byte)(length % 128 + 128)); length /= 128; }
                stream.WriteByte((byte)length);
            }
            stream.Write(bytes, 0, bytes.Length);
        }

        static byte[] BigEndian(int value)
        {
            return new byte[] { (byte)(value >> 24), (byte)(value >> 16), (byte)(value >> 8), (byte)value };
        }

        // ---------------- 收 ----------------

        static string Receive(NetworkStream stream, Func<int> timeLeft)
        {
            var body = new MemoryStream();
            int status = 0;
            while (true)
            {
                var frame = ReadFrame(stream, timeLeft);
                bool ours = frame.Stream == StreamId;

                if (frame.Type == Settings && !frame.Has(Ack)) WriteFrame(stream, Settings, Ack, 0, new byte[0]);
                else if (frame.Type == Ping && !frame.Has(Ack)) WriteFrame(stream, Ping, Ack, 0, frame.Payload);
                else if (frame.Type == Headers && ours)
                {
                    // 1xx 只是“稍等”，后面还有正式的；正文之后的头不含状态码，不看。
                    // 头太长时后面还会跟几帧（CONTINUATION），状态码一定在第一帧里，后面的直接跳过
                    if (status < 200) status = ReadStatus(StripPadding(frame, frame.Has(HasPriority) ? PriorityFieldSize : 0));
                }
                else if (frame.Type == Data && ours)
                {
                    var data = StripPadding(frame, 0);
                    if (body.Length + data.Count > MaxBodySize) throw new Http2Exception(I18n.L("回复太大", "the reply is too large"));
                    body.Write(data.Array, data.Offset, data.Count);
                }
                else if (frame.Type == Reset && ours) throw new Http2Exception(I18n.L("对方取消了请求，错误码 ", "the request was cancelled, error code ") + ReadInt(frame.Payload, 0));
                else if (frame.Type == GoAway && (ReadInt(frame.Payload, 0) & int.MaxValue) < StreamId)
                    throw new Http2Exception(I18n.L("对方不接受这个连接，错误码 ", "the connection was refused, error code ") + ReadInt(frame.Payload, 4));

                bool finished = ours && (frame.Type == Data || frame.Type == Headers) && frame.Has(EndStream);
                if (!finished) continue;
                if (status != 200) throw new Http2Exception("HTTP " + status);
                return Encoding.UTF8.GetString(body.ToArray());
            }
        }

        static Frame ReadFrame(NetworkStream stream, Func<int> timeLeft)
        {
            var header = ReadExactly(stream, FrameHeaderSize, timeLeft);
            if (Encoding.ASCII.GetString(header, 0, 5) == "HTTP/")
                throw new Http2Exception(I18n.L("对方说的是 HTTP/1，不是 HTTP/2", "the server speaks HTTP/1, not HTTP/2"));
            int length = header[0] << 16 | header[1] << 8 | header[2];
            if (length > MaxFrameSize) throw new Http2Exception(I18n.L("看不懂对方的回复，可能不是 HTTP/2", "could not understand the reply; it may not be HTTP/2"));
            var frame = new Frame();
            frame.Type = header[3];
            frame.Flags = header[4];
            frame.Stream = ReadInt(header, 5) & int.MaxValue;   // 最高位没有用，去掉
            frame.Payload = ReadExactly(stream, length, timeLeft);
            return frame;
        }

        static byte[] ReadExactly(NetworkStream stream, int count, Func<int> timeLeft)
        {
            var bytes = new byte[count];
            int got = 0;
            while (got < count)
            {
                int wait = timeLeft();
                if (wait <= 0) throw new TimeoutException();
                // 不用 ReadTimeout：它超时后报的是普通 IOException，和真的断线分不清
                var reading = stream.BeginRead(bytes, got, count - got, null, null);
                if (!reading.AsyncWaitHandle.WaitOne(wait)) throw new TimeoutException();
                int n = stream.EndRead(reading);
                if (n == 0) throw new Http2Exception(I18n.L("对方断开了连接", "the server closed the connection"));
                got += n;
            }
            return bytes;
        }

        // 对方可以在内容后面垫没用的字节：第一个字节是垫了多少。skip 是内容前面另外要跳过的
        static ArraySegment<byte> StripPadding(Frame frame, int skip)
        {
            int start = skip, end = frame.Payload.Length;
            if (frame.Has(Padded))
            {
                if (end == 0) throw new Http2Exception(I18n.L("回复的格式不对", "malformed reply"));
                start++;
                end -= frame.Payload[0];
            }
            if (start > end) throw new Http2Exception(I18n.L("回复的格式不对", "malformed reply"));
            return new ArraySegment<byte>(frame.Payload, start, end - start);
        }

        static int ReadInt(byte[] bytes, int offset)
        {
            if (bytes.Length < offset + 4) throw new Http2Exception(I18n.L("回复的格式不对", "malformed reply"));
            return bytes[offset] << 24 | bytes[offset + 1] << 16 | bytes[offset + 2] << 8 | bytes[offset + 3];
        }

        // ---------------- 状态码 ----------------

        // 协议规定状态码一定排在最前面，所以只读第一项，后面的不用解
        static readonly int[] StatusByIndex = { 200, 204, 206, 304, 400, 404, 500 };   // 固定编号 8 到 14
        const int FirstStatusIndex = 8;

        static int ReadStatus(ArraySegment<byte> fragment)
        {
            var block = new byte[fragment.Count];
            Array.Copy(fragment.Array, fragment.Offset, block, 0, block.Length);
            int at = 0;
            while (at < block.Length && (block[at] & 0xE0) == 0x20)   // 开头可能先调整记忆表的大小，和我们无关，跳过
            {
                bool more = (block[at] & 0x1F) == 0x1F;
                at++;
                while (more && at < block.Length) more = (block[at++] & 0x80) != 0;
            }
            if (at >= block.Length) throw NoStatus();

            int first = block[at++];
            if ((first & 0x80) != 0)   // 名字和值都是固定编号
            {
                int index = (first & 0x7F) - FirstStatusIndex;
                if (index < 0 || index >= StatusByIndex.Length) throw NoStatus();
                return StatusByIndex[index];
            }

            // 名字是固定编号，值另外写。最高两位是 01 时编号占 6 位，否则占 4 位
            int name = (first & 0x40) != 0 ? first & 0x3F : first & 0x0F;
            if (name < FirstStatusIndex || name >= FirstStatusIndex + StatusByIndex.Length || at >= block.Length) throw NoStatus();
            bool compressed = (block[at] & 0x80) != 0;
            int length = block[at++] & 0x7F;
            if (length == 0 || length > 3 || at + length > block.Length) throw NoStatus();   // 状态码只有三位数字
            string digits = compressed ? DecodeDigits(block, at, length) : Encoding.ASCII.GetString(block, at, length);
            int status;
            if (digits.Length != 3 || !int.TryParse(digits, out status)) throw NoStatus();
            return status;
        }

        // 协议的压缩表里，0 到 2 是五位（00000 到 00010），3 到 9 是六位（011001 到 011111）。状态码只有数字，认这十个就够
        static string DecodeDigits(byte[] block, int start, int length)
        {
            int bits = 0;
            for (int i = 0; i < length; i++) bits = bits << 8 | block[start + i];
            int left = length * 8;
            var digits = new StringBuilder();
            while (digits.Length < 3 && left >= 5)
            {
                int five = bits >> (left - 5) & 0x1F;
                if (five <= 2) { digits.Append(five); left -= 5; continue; }
                int six = left >= 6 ? bits >> (left - 6) & 0x3F : 0;
                if (six < 0x19 || six > 0x1F) throw NoStatus();
                digits.Append(six - 0x19 + 3);
                left -= 6;
            }
            return digits.ToString();
        }

        static Http2Exception NoStatus()
        {
            return new Http2Exception(I18n.L("回复里没有状态码", "no status code in the reply"));
        }
    }
}
