using System;
using System.Collections.Generic;
using System.Globalization;

namespace LightyOS.Setup
{
    public class Choice
    {
        public string Label;
        public string Value;
        public override string ToString() => Label;
    }

    public static class Locales
    {
        public static readonly Choice[] Keyboards = Parse(
            "English (US)=us;English (UK)=uk;Spanish (Spain)=es;Spanish (Latin America)=la-latin1;French=fr-latin1;French (Belgium)=be-latin1;" +
            "French (Switzerland)=fr_CH-latin1;German=de-latin1;German (Switzerland)=sg-latin1;Italian=it;Portuguese (Portugal)=pt-latin1;" +
            "Portuguese (Brazil)=br-abnt2;Dutch=nl;Danish=dk-latin1;Norwegian=no-latin1;Swedish=sv-latin1;Finnish=fi;Icelandic=is-latin1;" +
            "Polish=pl;Czech=cz;Slovak=sk-qwertz;Hungarian=hu;Romanian=ro;Croatian=croat;Slovenian=slovene;Turkish=trq;Greek=gr;" +
            "Russian=ru;Ukrainian=ua-utf;Hebrew=il;Japanese=jp106;Dvorak=dvorak");

        static readonly Dictionary<string, string> KeyboardByCulture = Map(
            "en-GB=uk;en=us;es-ES=es;es=la-latin1;fr-BE=be-latin1;nl-BE=be-latin1;fr-CH=fr_CH-latin1;fr=fr-latin1;de-CH=sg-latin1;de=de-latin1;" +
            "it=it;pt-BR=br-abnt2;pt=pt-latin1;nl=us;da=dk-latin1;nb=no-latin1;nn=no-latin1;sv=sv-latin1;fi=fi;is=is-latin1;pl=pl;cs=cz;" +
            "sk=sk-qwertz;hu=hu;ro=ro;hr=croat;sl=slovene;tr=trq;el=gr;ru=ru;uk=ua-utf;he=il;ja=jp106");

        static readonly Dictionary<string, string> ZoneByWindowsId = Map(
            "UTC=UTC;GMT Standard Time=Europe/London;Greenwich Standard Time=Atlantic/Reykjavik;W. Europe Standard Time=Europe/Berlin;" +
            "Romance Standard Time=Europe/Paris;Central Europe Standard Time=Europe/Budapest;Central European Standard Time=Europe/Warsaw;" +
            "GTB Standard Time=Europe/Bucharest;E. Europe Standard Time=Europe/Chisinau;FLE Standard Time=Europe/Kyiv;Turkey Standard Time=Europe/Istanbul;" +
            "Russian Standard Time=Europe/Moscow;Belarus Standard Time=Europe/Minsk;Israel Standard Time=Asia/Jerusalem;Egypt Standard Time=Africa/Cairo;" +
            "Morocco Standard Time=Africa/Casablanca;South Africa Standard Time=Africa/Johannesburg;W. Central Africa Standard Time=Africa/Lagos;" +
            "E. Africa Standard Time=Africa/Nairobi;Arab Standard Time=Asia/Riyadh;Arabian Standard Time=Asia/Dubai;Arabic Standard Time=Asia/Baghdad;" +
            "Iran Standard Time=Asia/Tehran;Pakistan Standard Time=Asia/Karachi;India Standard Time=Asia/Kolkata;Sri Lanka Standard Time=Asia/Colombo;" +
            "Nepal Standard Time=Asia/Kathmandu;Bangladesh Standard Time=Asia/Dhaka;SE Asia Standard Time=Asia/Bangkok;China Standard Time=Asia/Shanghai;" +
            "Singapore Standard Time=Asia/Singapore;Taipei Standard Time=Asia/Taipei;W. Australia Standard Time=Australia/Perth;Tokyo Standard Time=Asia/Tokyo;" +
            "Korea Standard Time=Asia/Seoul;AUS Central Standard Time=Australia/Darwin;Cen. Australia Standard Time=Australia/Adelaide;" +
            "E. Australia Standard Time=Australia/Brisbane;AUS Eastern Standard Time=Australia/Sydney;Tasmania Standard Time=Australia/Hobart;" +
            "New Zealand Standard Time=Pacific/Auckland;Hawaiian Standard Time=Pacific/Honolulu;Alaskan Standard Time=America/Anchorage;" +
            "Pacific Standard Time=America/Los_Angeles;US Mountain Standard Time=America/Phoenix;Mountain Standard Time=America/Denver;" +
            "Central Standard Time=America/Chicago;Central America Standard Time=America/Guatemala;Central Standard Time (Mexico)=America/Mexico_City;" +
            "Canada Central Standard Time=America/Regina;Eastern Standard Time=America/New_York;Eastern Standard Time (Mexico)=America/Cancun;" +
            "Cuba Standard Time=America/Havana;SA Pacific Standard Time=America/Bogota;Atlantic Standard Time=America/Halifax;" +
            "Venezuela Standard Time=America/Caracas;SA Western Standard Time=America/La_Paz;Pacific SA Standard Time=America/Santiago;" +
            "Paraguay Standard Time=America/Asuncion;Newfoundland Standard Time=America/St_Johns;Argentina Standard Time=America/Argentina/Buenos_Aires;" +
            "E. South America Standard Time=America/Sao_Paulo;SA Eastern Standard Time=America/Cayenne;Montevideo Standard Time=America/Montevideo;" +
            "Azores Standard Time=Atlantic/Azores");

        static readonly string[] ExtraZones =
        {
            "Europe/Madrid", "Atlantic/Canary", "Europe/Lisbon", "Europe/Dublin", "Europe/Rome", "Europe/Amsterdam", "Europe/Brussels", "Europe/Vienna",
            "Europe/Zurich", "Europe/Stockholm", "Europe/Oslo", "Europe/Copenhagen", "Europe/Helsinki", "Europe/Athens", "Europe/Prague",
            "Europe/Sofia", "Asia/Manila", "Asia/Jakarta", "Asia/Hong_Kong", "America/Lima", "America/Guayaquil", "America/Toronto", "America/Vancouver"
        };

        public static string DefaultKeyboard(CultureInfo culture)
        {
            return KeyboardByCulture.TryGetValue(culture.Name, out string map) || KeyboardByCulture.TryGetValue(culture.TwoLetterISOLanguageName, out map) ? map : "us";
        }

        public static string DefaultZone(string windowsId, string region)
        {
            if (windowsId == "Romance Standard Time" && region == "ES") return "Europe/Madrid";
            return ZoneByWindowsId.TryGetValue(windowsId, out string zone) ? zone : "UTC";
        }

        public static string[] Zones()
        {
            var zones = new SortedSet<string>(ZoneByWindowsId.Values, StringComparer.Ordinal);
            zones.UnionWith(ExtraZones);
            var list = new string[zones.Count];
            zones.CopyTo(list);
            return list;
        }

        static Choice[] Parse(string text)
        {
            return Array.ConvertAll(text.Split(';'), item =>
            {
                int split = item.LastIndexOf('=');
                return new Choice { Label = item.Substring(0, split), Value = item.Substring(split + 1) };
            });
        }

        static Dictionary<string, string> Map(string text)
        {
            var map = new Dictionary<string, string>();
            foreach (Choice choice in Parse(text)) map[choice.Label] = choice.Value;
            return map;
        }
    }
}
