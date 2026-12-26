using System;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Text;

namespace LightyOS.Setup
{
    public static class Sha512Crypt
    {
        const string Alphabet = "./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
        const int Rounds = 5000;

        public static string Hash(string password)
        {
            var random = new byte[16];
            using (var rng = RandomNumberGenerator.Create()) rng.GetBytes(random);
            var salt = new StringBuilder();
            foreach (byte b in random) salt.Append(Alphabet[b & 63]);
            return Hash(password, salt.ToString());
        }

        public static string Hash(string password, string salt)
        {
            byte[] key = new UTF8Encoding(false).GetBytes(password);
            byte[] saltBytes = Encoding.ASCII.GetBytes(salt);
            using (var sha = SHA512.Create())
            {
                byte[] b = sha.ComputeHash(Join(key, saltBytes, key));
                var a = new List<byte>();
                a.AddRange(key);
                a.AddRange(saltBytes);
                a.AddRange(Repeat(b, key.Length));
                for (int n = key.Length; n > 0; n >>= 1) a.AddRange((n & 1) != 0 ? b : key);
                byte[] digest = sha.ComputeHash(a.ToArray());

                var dp = new List<byte>();
                for (int i = 0; i < key.Length; i++) dp.AddRange(key);
                byte[] p = Repeat(sha.ComputeHash(dp.ToArray()), key.Length);

                var ds = new List<byte>();
                for (int i = 0; i < 16 + digest[0]; i++) ds.AddRange(saltBytes);
                byte[] s = Repeat(sha.ComputeHash(ds.ToArray()), saltBytes.Length);

                for (int i = 0; i < Rounds; i++)
                {
                    var c = new List<byte>();
                    c.AddRange((i & 1) != 0 ? p : digest);
                    if (i % 3 != 0) c.AddRange(s);
                    if (i % 7 != 0) c.AddRange(p);
                    c.AddRange((i & 1) != 0 ? digest : p);
                    digest = sha.ComputeHash(c.ToArray());
                }
                return "$6$" + salt + "$" + Encode(digest);
            }
        }

        static string Encode(byte[] d)
        {
            var text = new StringBuilder();
            int x = 0, y = 21, z = 42;
            for (int i = 0; i < 21; i++)
            {
                Append(text, (d[x] << 16) | (d[y] << 8) | d[z], 4);
                int t = x;
                x = y + 1;
                y = z + 1;
                z = t + 1;
            }
            Append(text, d[63], 2);
            return text.ToString();
        }

        static void Append(StringBuilder text, int value, int count)
        {
            while (count-- > 0)
            {
                text.Append(Alphabet[value & 63]);
                value >>= 6;
            }
        }

        static byte[] Repeat(byte[] block, int length)
        {
            var result = new byte[length];
            for (int i = 0; i < length; i++) result[i] = block[i % block.Length];
            return result;
        }

        static byte[] Join(params byte[][] parts)
        {
            var all = new List<byte>();
            foreach (byte[] part in parts) all.AddRange(part);
            return all.ToArray();
        }
    }
}
