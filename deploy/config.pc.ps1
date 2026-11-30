<#
    config.pc.ps1 - the on-prem "Doc Pharma Server" Windows PC.

    Used by migrate.ps1 (database migrations): MySQL paths, the credentials file,
    BackupDir and LogDir. The Tomcat deploy scripts (git-deploy.ps1,
    tomcat-deploy.ps1, tomcat-rollback.ps1) keep their own paths in
    tomcat-common.ps1.

    Since 31 Oct 2026 staff use Tomcat on port 8080 (frontend + backend). The
    WarDir/StartBat/BackendPort values below describe the older port-6009
    backend; migrate.ps1 does not use them, they stay only because lib.ps1
    validates the full set.

    These values were read off the PC on 22 Oct 2026 (Tomcat details 30 Nov 2026).
#>

@{
    # What this machine is called in logs and prompts.
    Name = 'Doc Pharma Server (on-prem PC)'

    # ---- backend ----------------------------------------------------------
    WarDir  = 'H:\Ihealthpharm\JavaCode'
    WarName = 'Ihealthpharm-0.0.1-SNAPSHOT.war'

    BackendPort = 6009

    # How the backend is started and stopped on this machine.
    #   'bat' - a .bat file opens a console window; stopping means killing the
    #           java process that holds BackendPort (this PC)
    #   'pm2' - pm2 start/stop/restart by app name (the HostAfrica server)
    BackendControl = 'bat'
    StartBat       = 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs\Startup\IHP-JAVA_START.bat'
    Pm2AppName     = ''

    # Seconds to wait for the backend to answer on BackendPort. The new build
    # takes roughly 75s, so leave plenty of room.
    StartupWaitSec = 180

    # ---- frontend ---------------------------------------------------------
    # The folder whose CONTENTS are the Angular build.
    FrontendDir = 'C:\Program Files\apache-tomcat-9.0.33\webapps\ROOT'

    # The API address a build must contain to be correct FOR THIS MACHINE.
    # The check warns loudly if the build points somewhere else - which is how
    # an ipharmke.com build would otherwise end up on the on-prem PC.
    #
    # Since 31 Oct 2026 this PC's frontend uses the RELATIVE address
    # '/ihealthpharmservice/' (the browser calls the same host it loaded the app
    # from). The -Check regex only finds absolute http(s) addresses, so for a
    # correct build it reports 'could not find an API address' - that is expected.
    # A build that shows ANY absolute address is wrong for this PC.
    ExpectedApiUrl = '/ihealthpharmservice/'

    # ---- database ---------------------------------------------------------
    Schema    = 'ihealthpharm'
    MysqlExe  = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe'
    MysqlDump = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqldump.exe'

    # A [client] section holding user and password. Never put credentials in
    # these scripts or on a command line. See the README.
    MysqlCnf  = 'H:\Ihealthpharm\backup.cnf'

    # Tables left out of the pre-DEPLOY dump.
    #
    # Measured 26 Oct 2026: the schema is 26.4 GB, and stock_movement_working
    # alone is 24.5 GB. All *_working tables together are 25.1 GB - about 95% of
    # the database - while the real data is around 1.3 GB. Dumping the lot takes
    # 20-40 minutes of heavy disk reading on a server people are selling from.
    #
    # Only list a table here if it is genuinely rebuilt by the application or a
    # nightly job. If one of these turns out to matter, a restore from this dump
    # brings it back EMPTY.
    #
    # migrate.ps1 ignores this: it works out the tables each migration actually
    # touches and dumps only those.
    DumpExcludeTables = @(
        # 'stock_movement_working'
        # 'stock_history_by_date_working'
    )

    # ---- working folders --------------------------------------------------
    # Dumps and backups are large; keep them off the C: system drive.
    BackupDir = 'H:\Ihealthpharm\backups'
    LogDir    = 'H:\Ihealthpharm\deploy-logs'
}
