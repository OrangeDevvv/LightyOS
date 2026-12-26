using System;
using System.Collections.Generic;
using System.ComponentModel;

namespace LightyOS.Setup
{
    static class Firmware
    {
        const string Global = "{8be4df61-93ca-11d2-aa0d-00e098032b8c}";
        const string EntryName = "LightyOS Setup";

        public static bool SecureBootEnabled
        {
            get
            {
                byte[] value = Native.ReadVariable("SecureBoot", Global);
                return value != null && value.Length > 0 && value[0] == 1;
            }
        }

        public static void AddSetupEntry(StagingPartition partition, string file)
        {
            RemoveSetupEntry();
            byte[] option = BootOption.Build(EntryName, partition.Number, (ulong)(partition.Offset / partition.SectorSize), (ulong)(partition.Size / partition.SectorSize), partition.Guid, file);
            for (int i = 0; i < 0x1000; i++)
            {
                if (Native.ReadVariable(Name(i), Global) != null) continue;
                Native.WriteVariable(Name(i), Global, option);
                List<ushort> order = ReadOrder();
                order.Add((ushort)i);
                WriteOrder(order);
                Native.WriteVariable("BootNext", Global, BitConverter.GetBytes((ushort)i));
                return;
            }
            throw new SetupException("The firmware has no room for another boot entry.");
        }

        public static void RemoveSetupEntry() => RemoveEntries(EntryName);

        public static void RemoveEntries(string name)
        {
            List<ushort> order = ReadOrder();
            foreach (ushort id in order.ToArray())
            {
                if (BootOption.Description(Native.ReadVariable(Name(id), Global)) != name) continue;
                order.RemoveAll(other => other == id);
                WriteOrder(order);
                Native.WriteVariable(Name(id), Global, new byte[0]);
                byte[] next = Native.ReadVariable("BootNext", Global);
                if (next != null && next.Length == 2 && BitConverter.ToUInt16(next, 0) == id) Native.WriteVariable("BootNext", Global, new byte[0]);
            }
        }

        public static void BootOnce(string name)
        {
            foreach (ushort id in ReadOrder())
            {
                if (BootOption.Description(Native.ReadVariable(Name(id), Global)) != name) continue;
                Native.WriteVariable("BootNext", Global, BitConverter.GetBytes(id));
                return;
            }
        }

        static string Name(int id) => "Boot" + id.ToString("X4");

        static List<ushort> ReadOrder()
        {
            var order = new List<ushort>();
            byte[] data = Native.ReadVariable("BootOrder", Global);
            if (data == null) return order;
            for (int i = 0; i + 1 < data.Length; i += 2) order.Add(BitConverter.ToUInt16(data, i));
            return order;
        }

        static void WriteOrder(List<ushort> order)
        {
            var data = new byte[order.Count * 2];
            for (int i = 0; i < order.Count; i++) BitConverter.GetBytes(order[i]).CopyTo(data, i * 2);
            Native.WriteVariable("BootOrder", Global, data);
        }
    }
}
