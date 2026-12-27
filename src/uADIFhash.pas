const h_BAND = 38644;
const h_CALL = 39148;
const h_CNTY = 40057;
const h_COMMENT = 64732;
const h_CONT = 40068;
const h_DXCC = 41051;
const h_EQSL_QSLRDATE = 16564;
const h_EQSL_QSLSDATE = 20660;
const h_EQSL_QSL_RCVD = 9254;
const h_EQSL_QSL_SENT = 9590;
const h_FREQ = 41721;
const h_GRIDSQUARE = 49397;
const h_IOTA = 43169;
const h_ITUZ = 43522;
const h_LOTW_QSLRDATE = 51300;
const h_LOTW_QSLSDATE = 47204;
const h_LOTW_QSL_RCVD = 39926;
const h_LOTW_QSL_SENT = 40262;
const h_MODE = 45093;
const h_SUBMODE = 20190;
const h_MY_GRIDSQUARE = 30286;
const h_NAME = 44781;
const h_NOTES = 38270;
const h_PFX = 5768;
const h_QSLMSG = 24113;
const h_QSLRDATE = 46770;
const h_QSLSDATE = 50866;
const h_QSL_RCVD = 45612;
const h_QSL_SENT = 44924;
const h_QSL_VIA = 5498;
const h_QSO_DATE = 1727;
const h_QTH = 5928;
const h_RST_RCVD = 45576;
const h_RST_SENT = 44888;
const h_SRX = 6056;
const h_SRX_STRING = 59227;
const h_STX = 6072;
const h_STX_STRING = 61787;
const h_CONTEST_ID = 33914;
const h_DARC_DOK = 63762;
const h_TIME_OFF = 39033;
const h_TIME_ON = 62223;
const h_TX_PWR = 21722;
const h_EOH = 5120;
const h_EOR = 5130;
const h_APP_CQRLOG_QSLS = 24064;
const h_APP_CQRLOG_QSLR = 24065;
const h_APP_CQRLOG_PROFILE = 28498;
const h_APP_CQRLOG_PROFILE_NR = 48572;
const h_APP_CQRLOG_PROFILE_GRID = 24483;
const h_APP_CQRLOG_PROFILE_QTH = 61277;
const h_APP_CQRLOG_PROFILE_RIG = 61178;
const h_APP_CQRLOG_PROFILE_REMARKS = 41729;
const h_APP_CQRLOG_COUNTY = 54340;
const h_APP_CQRLOG_DXCC = 17864;
const h_CQZ = 5026;
const h_STATE = 60192;
const h_AWARD = 53520;
const h_PROP_MODE = 17551;
const h_SAT_NAME = 39545;
const h_FREQ_RX = 2926;
const h_OP = 16130;

//max length                               database lenght
const l_BAND = 6;//10;                     // band             varchar(6)        FIXED if longer than database
const l_CALL = 20;//30;                     // callsign         varchar(20)
const l_CNTY = 30;//50;                     // county           varchar(30)
const l_COMMENT = 200;//250;                 // remarks          varchar(200)
const l_CONT = 2;                      // cont             varchar(3)
const l_DXCC = 16;                     // qso_dxcc         int(11)
const l_EQSL_QSLRDATE = 10;            // eqsl_qslrdate    date
const l_EQSL_QSLSDATE = 10;            // eqsl_qslsdate    date
const l_EQSL_QSL_RCVD = 1;//2;             // eqsl_qsl_rcvd    varchar(1)
const l_EQSL_QSL_SENT = 1;//2;             // eqsl_qsl_sent    varchar(1)
const l_FREQ = 12;                     // freq             decimal(10,4)
const l_GRIDSQUARE = 6;                // loc              varchar(10)
const l_IOTA = 6;                      // iota             varchar(6)
const l_ITUZ = 2;                      // itu              int(11)
const l_LOTW_QSLRDATE = 10;            // lotw_qslrdate    date
const l_LOTW_QSLSDATE = 10;            // lotw_qslsdate    date
const l_LOTW_QSL_RCVD = 2;             // lotw_qslr        varchar(3)
const l_LOTW_QSL_SENT = 2;             // lotw_qsls        varchar(3)
const l_MODE = 12;                     // mode             varchar(12)
const l_SUBMODE = 12;                  // submode          this is never stored, no database column. Just for cqrmode conversion
const l_MY_GRIDSQUARE = 6;             // my_loc           varchar(10)
const l_NAME = 40;//50;                     // name             varchar(40)
const l_NOTES = 250;                   // notes.longremarks  varchar(256)
const l_PFX = 16;
const l_QSLMSG = 250;
const l_QSLRDATE = 10;                // qslr_date        varchar(10)
const l_QSLSDATE = 10;                // qsls_date        varchar(10)
const l_QSL_RCVD = 3;//5;                 // qsl_r            varchar(3)
const l_QSL_SENT = 4;//5;                 // qsl_s            varchar(4)
const l_QSL_VIA = 30;//20;                 // qsl_via          varchar(30)    FIXED if shorter than database
const l_QSO_DATE = 10;                // qsodate          date
const l_QTH = 60;//250;                    // qth              varchar(60)
const l_RST_RCVD = 20;//6;                 // rst_r            varchar(20)    FIXED if shorter than database
const l_RST_SENT = 20;//6;                 // rst_s            varchar(20)    FIXED if shorter than database
const l_SRX = 6;                      // srx              varchar(6)
const l_SRX_STRING = 50;//250;             // srx_string       varchar(50)
const l_STX = 6;                      // stx              varchar(6)
const l_STX_STRING = 50;//250;             // stx_string       varchar(50)
const l_CONTEST_ID = 40;//250;             // contestname      varchar(40)
const l_DARC_DOK = 12;                // dok              varchar(12)
const l_TIME_OFF = 5;                 // time_off         varchar(5)
const l_TIME_ON = 5;                  // time_on          varchar(5)
const l_TX_PWR = 10;// 5;                   // pwr              varchar(10)   FIXED if shorter than database
const l_EOH = 250;
const l_EOR = 250;
const l_APP_CQRLOG_QSLS = 4;
const l_APP_CQRLOG_QSLR = 4;
const l_APP_CQRLOG_PROFILE = 800;           // all the fields below and the separators
const l_APP_CQRLOG_PROFILE_NR = 10;    // profiles.nr       int(11)
const l_APP_CQRLOG_PROFILE_GRID = 6;   // profiles.locator  varchar(6)
const l_APP_CQRLOG_PROFILE_QTH = 250;  // profiles.qth      varchar(250)
const l_APP_CQRLOG_PROFILE_RIG = 250;  // profiles.rig      varchar(250)
const l_APP_CQRLOG_PROFILE_REMARKS = 250; // profiles.remarks varchar(250)
const l_APP_CQRLOG_COUNTY = 250;
const l_APP_CQRLOG_DXCC = 16;
const l_CQZ = 3;                      // waz              int(11)
const l_STATE = 4;//3;                    // state            varchar(4)
const l_AWARD = 50;//250;                  // award            varchar(50)
const l_POWER = 10;                   // pwr              varchar(10)
const l_PROP_MODE = 30;               // prop_mode        varchar(30)
const l_SAT_NAME = 30;                // satellite        varchar(30)
const l_FREQ_RX = 30;                 // rxfreq           decimal(10,4)
const l_OP = 20;//30;                      // operator         varchar(20)

                                      // adif             int(11)
                                      // profile          int(11)
                                      // idcall           varchar(20)
                                      // club_nr1         varchar(100)
                                      // club_nr2         varchar(100)
                                      // club_nr3         varchar(100)
                                      // club_nr4         varchar(100)
                                      // club_nr5         varchar(100)

//the tag names behind the h_ constants (h_OP is OPERATOR), sorted for a binary
//search: the hash has 16 bits, so a tag we do not import (APP_*, a newer ADIF
//field) can share the hash of one we do and would overwrite its value
const cAdifTagNames : array[0..61] of String = (
  'APP_CQRLOG_COUNTY', 'APP_CQRLOG_DXCC', 'APP_CQRLOG_PROFILE',
  'APP_CQRLOG_PROFILE_GRID', 'APP_CQRLOG_PROFILE_NR', 'APP_CQRLOG_PROFILE_QTH',
  'APP_CQRLOG_PROFILE_REMARKS', 'APP_CQRLOG_PROFILE_RIG',
  'APP_CQRLOG_QSLR', 'APP_CQRLOG_QSLS', 'AWARD', 'BAND', 'CALL', 'CNTY',
  'COMMENT', 'CONT', 'CONTEST_ID', 'CQZ', 'DARC_DOK', 'DXCC', 'EOH', 'EOR',
  'EQSL_QSLRDATE', 'EQSL_QSLSDATE', 'EQSL_QSL_RCVD', 'EQSL_QSL_SENT', 'FREQ',
  'FREQ_RX', 'GRIDSQUARE', 'IOTA', 'ITUZ', 'LOTW_QSLRDATE', 'LOTW_QSLSDATE',
  'LOTW_QSL_RCVD', 'LOTW_QSL_SENT', 'MODE', 'MY_GRIDSQUARE', 'NAME', 'NOTES',
  'OPERATOR', 'PFX', 'PROP_MODE', 'QSLMSG', 'QSLRDATE', 'QSLSDATE',
  'QSL_RCVD', 'QSL_SENT', 'QSL_VIA', 'QSO_DATE', 'QTH', 'RST_RCVD',
  'RST_SENT', 'SAT_NAME', 'SRX', 'SRX_STRING', 'STATE', 'STX', 'STX_STRING',
  'SUBMODE', 'TIME_OFF', 'TIME_ON', 'TX_PWR');
