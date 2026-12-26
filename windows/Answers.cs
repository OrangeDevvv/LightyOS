using System;
using System.Text;
using System.Text.RegularExpressions;

namespace LightyOS.Setup
{
    public class Answers
    {
        public const string Magic = "LIGHTYOS-ANSWERS-V1";
        public const string PathInImage = "lighty/answers.cfg";

        static readonly string[] Reserved = (
            "adm audio bin cdrom clock daemon dialout disk floppy input kmem kvm lp mail messagebus netdev nobody nogroup " +
            "render root sys tape tty users utmp uuidd video wheel games man news backup operator").Split(' ');

        public string Target;
        public bool Automatic;
        public string Mode;
        public int SizeGb;
        public long Start;
        public long Size;
        public long Offset;
        public string HostName;
        public string UserName;
        public string PasswordHash;
        public string Keymap;
        public string TimeZone;

        public static string CheckHostName(string name)
        {
            return Regex.IsMatch(name, @"\A[a-zA-Z0-9][a-zA-Z0-9-]{0,62}\z") ? null : "The computer name can only use letters, numbers and hyphens.";
        }

        public static string CheckUserName(string name)
        {
            if (!Regex.IsMatch(name, @"\A[a-z][a-z0-9_]{0,31}\z"))
                return "The user name must start with a lowercase letter and can only use lowercase letters, numbers and underscores.";
            if (Array.IndexOf(Reserved, name) >= 0 || name.StartsWith("systemd"))
                return "The user name \"" + name + "\" is reserved.";
            return null;
        }

        public byte[] ToBytes(int length)
        {
            var text = new StringBuilder();
            Action<string, object> add = (key, value) => text.Append(key).Append('=').Append(value).Append('\n');
            text.Append(Magic).Append('\n');
            add("state", "ready");
            add("target", Target);
            add("auto", Automatic ? 1 : 0);
            if (Target == "pc")
            {
                add("start", Start);
                add("size", Size);
            }
            else
            {
                add("offset", Offset);
                add("mode", Mode);
                add("size_gb", SizeGb);
            }
            if (Automatic)
            {
                add("hostname", HostName);
                add("username", UserName);
                add("password", PasswordHash);
                add("keymap", Keymap);
                add("timezone", TimeZone);
            }
            byte[] data = Encoding.ASCII.GetBytes(text.ToString());
            if (data.Length >= length) throw new SetupException("The configuration is too long.");
            var padded = new byte[length];
            for (int i = 0; i < length; i++) padded[i] = (byte)' ';
            data.CopyTo(padded, 0);
            padded[length - 1] = (byte)'\n';
            return padded;
        }
    }
}
