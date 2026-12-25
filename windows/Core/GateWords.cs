// Written by dev/words.mjs from the Mac's Gate.swift. Change the words there.
namespace Claudi;

public sealed partial class Gate {
  public static readonly Gate Send = new("send", @"שלח|לשלוח|תגיב|להגיב|תענה|לענות|תשיב|להשיב|פרסם|תעלה|להעלות|תודיע|להודיע|תשתף|לשתף|תזמן|(תגיד|להגיד|תכתוב|לכתוב|כתוב|תעביר|להעביר|תספר|לספר|תזכיר|להזכיר)\s+ל(?!י(\s|$|[,.?!])|נו(\s|$|[,.?!]))\S|(תעדכן|לעדכן|תשאל|לשאול|תזמין|להזמין)\s+את\s|\b(send|post|publish|reply|answer (him|her|them)|share|tell (?!me)|write to|let \S+ know)\b");
  public static readonly Gate Delete = new("delete", @"מחק|למחוק|תרוקן|לרוקן|תסיר|הסר|להסיר|תזרוק|לזרוק|תנקה|לנקות|נקה|תבטל|לבטל|בטל את|תאפס|לאפס|תפנה מקום|לפנות מקום|\b(delete|remove|erase|clean|clear|cancel|reset|discard)\b");
  public static readonly Gate Pay = new("pay", @"שלם|לשלם|קנה|תקנ|לקנות|תזמין|להזמין|תרכוש|לרכוש|תירשם|להירשם|לחייב|תחייב|\b(buy|pay|order|purchase|subscribe|charge)\b");
  public static readonly Gate Live = new("change a live system", @"\b(push|deploy|production|publish|release|merge|restart|fix|update|run)\b|פוש|תדחוף|לדחוף|דיפלוי|תעלה|להעלות|פרסם|לאוויר|פרודקשן|שחרר|תמזג|למזג|תפעיל|להפעיל|תאתחל|ריסטרט|תריץ|להריץ|תעדכן|לעדכן|תתקן|לתקן|תבצע|לבצע|עדכן|תקן");
  public static readonly Gate System = new("change the system of the computer", @"תתקין|להתקין|התקן|תגדיר|להגדיר|תזמן|לתזמן|כל יום|כל בוקר|כל שעה|תפעיל|להפעיל|install|set ?up|schedule|every (day|hour|morning)");
  public static readonly Gate Restart = new("restart or shut down", @"תפעיל מחדש|להפעיל מחדש|הפעלה מחדש|תאתחל|לאתחל|ריסטרט|תכבה|לכבות|כבה את|restart|reboot|shut ?down|turn off");
  public static readonly Gate Wide = new("wide or system change", @"(?!)");
  public static readonly Gate Change = new("change", @"תוסיף|להוסיף|תוסיפי|הוסף|תיצור|ליצור|צור|תפתח|לפתוח|פתח|תעדכן|לעדכן|עדכן|תשנה|לשנות|שנה את|תתקן|לתקן|תקן|תרשום|לרשום|רשום|תקבע|לקבוע|קבע|תזיז|להזיז|תדחה|לדחות|תקדים|להקדים|תסמן|לסמן|סמן|תגדיר|להגדיר|תכניס|להכניס|תעביר|להעביר|תסגור|לסגור|סגור|תפעיל|להפעיל|תריץ|להריץ|תתחיל|להתחיל|תעצור|לעצור|תשמור|לשמור|שמור|תכתוב|לכתוב|כתוב|תזכיר|להזכיר|תעשה|לעשות|תבצע|לבצע|תסדר|לסדר|תשלים|להשלים|תשייך|לשייך|תחבר|לחבר|תנתק|לנתק|תכין|להכין|\b(add|create|update|edit|set|change|fix|schedule|move|mark|open|close|start|stop|run|save|write|book|remind|assign|make|do it)\b");
  public static readonly Gate[] Kinds = [Send, Delete, Pay, Wide, Live, System, Restart, Change];
  const string HoldWords = @"(?<!אל )(?<!בלי )(?<!לא )(?<!\S)ו?(תחכה|תחכי|תמתין|חכה|המתן|לחכות|להמתין)\s*(לי|לאישור|לאישורי|רגע|עם ה|לפני|שאני|שאאשר|עד שא|$|[,.!])|באישור שלי|אחרי שאאשר|(תראה|תקריא|תגיד|תשלח|להראות) לי (קודם|לפני)|קודם (תראה|תקריא|תגיד|תשאל|תכין)|(תשאל|תתייעץ)( אותי| איתי)? (לפני|קודם)|לפני ש?(אתה )?(שולח|מפרסם|מוחק|משלם|מעלה|תשלח|תפרסם|תמחק)|רק (תכין|להכין|תכתוב|תנסח|תמלא)|טיוטה|wait for (me|my)|(?<!don't )wait$|draft|show me (first|before)|before (you )?(send|post|publish|delete|pay|push|deploy)|(ask|check with) me (first|before)|only prepare";
  const string AheadWords = @"עד הסוף|בלי לשאול|אל תשאל|בלי לחכות|אל תחכה|לא צריך (לחכות|אישור|לשאול)|בלי אישור|יש לך אישור|אני מאשר|without asking|don't (ask|wait)|go ahead|all the way|no need to (ask|wait)";
  const string ToldWords = @"\S*(נשלח|נמחק)\S*|(?<!\S)(ש|ה|וש)?(שלח|מחק)(ת|תם|ה|ו|תי|נו)(?=[\s,.?!]|$)|(?<!\S)(מי|מה|איזה|איזו|מתי|כמה|איפה|האם)\s([^,.?!]*\s)?ש?(שלח|מחק|קנה)(?=[\s,.?!]|$)";
}
