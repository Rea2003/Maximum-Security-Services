/* =========================================================
   Maximum Security Services - Relational Database Script
   ========================================================= */

/* RUN THIS SCRIPT TO CREATE AND POPULATE THE ENTIRE MaximumSecurity DATABASE AND ITS OBJECTS
** TO RESTORE THE MaximumSecurity DATABASE TO ITS ORIGINAL STATE, SIMPLY RE-RUN THIS SCRIPT
** NOTE THAT IF YOU RE-RUN THIS SCRIPT, YOU LOSE ALL CHANGES MADE TO THE ORIGINAL MaximumSecurity DATABASE
*/


USE master;
GO

/* Force-drops the existing MaximumSecurity database so the script can recreate it from scratch */
IF DB_ID(N'MaximumSecurity') IS NOT NULL
BEGIN
    DECLARE @Kill nvarchar(max) = N'';
    SELECT @Kill += N'KILL ' + CONVERT(varchar(10), session_id) + N';'
    FROM   sys.dm_exec_sessions
    WHERE  database_id = DB_ID(N'MaximumSecurity');
    EXEC (@Kill);            -- disconnect everyone

    DROP DATABASE MaximumSecurity;
END
GO

/* Creating a database, filegroups & files */
CREATE DATABASE MaximumSecurity
ON  PRIMARY (
        NAME = N'MaximumSecurity_Data',
        FILENAME = N'C:\SQLData\MaximumSecurity_Data.mdf',
        SIZE = 100MB, FILEGROWTH = 10MB)
LOG ON (
        NAME = N'MaximumSecurity_Log',
        FILENAME = N'C:\SQLLogs\MaximumSecurity_Log.ldf',
        SIZE = 100MB, FILEGROWTH = 20MB);
GO

ALTER DATABASE MaximumSecurity SET RECOVERY SIMPLE;
GO
USE MaximumSecurity;
GO

/* Ensuring that the dedicated application schema 'sec' exists before any objects are created under it */
IF SCHEMA_ID(N'sec') IS NULL
    EXEC('CREATE SCHEMA sec AUTHORIZATION dbo');
GO


/* =========================================================
   Creating Tables
   ========================================================= */

/* CLIENT – customers */
CREATE TABLE sec.Client (
    ClientID      INT IDENTITY(1,1)  CONSTRAINT PK_Client PRIMARY KEY,
    Name          NVARCHAR(100)      NOT NULL,
    ContactName   NVARCHAR(100)      NOT NULL,
    Phone         VARCHAR(20)        NOT NULL,
    Email         VARCHAR(255)       NOT NULL UNIQUE,
    StreetAddress NVARCHAR(255)      NOT NULL,
    City          NVARCHAR(100),
    Province      NVARCHAR(100),
    PostalCode    VARCHAR(10),
    CreatedTS     DATETIME2          DEFAULT SYSUTCDATETIME()
);

/* COMMUNITY – suburbs / estates (for community CCTV) */
CREATE TABLE sec.Community (
    CommunityID   INT IDENTITY(1,1)  CONSTRAINT PK_Community PRIMARY KEY,
    Name          NVARCHAR(100)      NOT NULL,
    Municipality  NVARCHAR(100)
);

/* PROPERTY – individual client sites */
CREATE TABLE sec.Property (
    PropertyID    INT IDENTITY(1,1)  CONSTRAINT PK_Property PRIMARY KEY,
    ClientID      INT                NOT NULL,
    CommunityID   INT                NULL,
    AddressLine1  NVARCHAR(200)      NOT NULL,
    AddressLine2  NVARCHAR(200)      NULL,
    GPSLat        DECIMAL(9,6)       NULL,
    GPSLong       DECIMAL(9,6)       NULL,
    Status        NVARCHAR(50)       NOT NULL DEFAULT 'Active', -- Active / Suspended / Closed
    CONSTRAINT FK_Property_Client
        FOREIGN KEY (ClientID)    REFERENCES sec.Client   (ClientID),
    CONSTRAINT FK_Property_Community
        FOREIGN KEY (CommunityID) REFERENCES sec.Community(CommunityID)
);

/* SERVICE_TYPE – catalogue of billable services */
CREATE TABLE sec.ServiceType (
    ServiceTypeID INT IDENTITY(1,1)  CONSTRAINT PK_ServiceType PRIMARY KEY,
    Description   NVARCHAR(100)      NOT NULL,
    IsMonthly     BIT                NOT NULL,
    BaseRate      DECIMAL(10,2)      NOT NULL
);

/* CONTRACT – agreement between client & service */
CREATE TABLE sec.Contract (
    ContractID    INT IDENTITY(1,1)  CONSTRAINT PK_Contract PRIMARY KEY,
    ClientID      INT                NOT NULL,
    ServiceTypeID INT                NOT NULL,
    StartDate     DATE               NOT NULL,
    EndDate       DATE               NULL,
    MonthlyFee    DECIMAL(10,2)      NULL,
    Status        NVARCHAR(20)       NOT NULL DEFAULT 'Active', -- Active / Suspended / Cancelled
    CONSTRAINT FK_Contract_Client
        FOREIGN KEY (ClientID)      REFERENCES sec.Client     (ClientID),
    CONSTRAINT FK_Contract_ServiceType
        FOREIGN KEY (ServiceTypeID) REFERENCES sec.ServiceType(ServiceTypeID)
);

/* EMPLOYEE – responders, technicians, dispatchers */
CREATE TABLE sec.Employee (
    EmployeeID INT IDENTITY(1,1) CONSTRAINT PK_Employee PRIMARY KEY,
    FirstName  NVARCHAR(50)      NOT NULL,
    LastName   NVARCHAR(50)      NOT NULL,
    Role       NVARCHAR(50)      NOT NULL,  -- Responder / Technician / Dispatcher / Admin
    Phone      VARCHAR(20),
    Email      VARCHAR(255)      UNIQUE,
    HireDate   DATE              NOT NULL
);

/* MONITORING_EVENT – every alarm/CCTV analytic hit */
CREATE TABLE sec.MonitoringEvent (
    EventID      BIGINT IDENTITY(1,1) CONSTRAINT PK_MonitoringEvent PRIMARY KEY,
    PropertyID   INT            NOT NULL,
    EventTS      DATETIME2      NOT NULL,
    EventType    NVARCHAR(50)   NOT NULL, -- Panic, Intrusion, Fire, Camera-Spot
    EventDesc    NVARCHAR(255),
    IsFalseAlarm BIT            NOT NULL DEFAULT 0,
    CONSTRAINT FK_Event_Property
        FOREIGN KEY (PropertyID) REFERENCES sec.Property(PropertyID)
);

/* RESPONSE – armed-response dispatch per event */
CREATE TABLE sec.Response (
    ResponseID   BIGINT IDENTITY(1,1) CONSTRAINT PK_Response PRIMARY KEY,
    EventID      BIGINT         NOT NULL UNIQUE, -- 1-to-1 with MonitoringEvent
    ResponderID  INT            NOT NULL,
    DispatchTS   DATETIME2      NOT NULL,
    ArrivalTS    DATETIME2      NULL,
    Outcome      NVARCHAR(100), -- False Alarm, Suspect Arrested, etc.
    Notes        NVARCHAR(255),
    CONSTRAINT FK_Response_Event
        FOREIGN KEY (EventID)    REFERENCES sec.MonitoringEvent(EventID),
    CONSTRAINT FK_Response_Employee
        FOREIGN KEY (ResponderID)REFERENCES sec.Employee      (EmployeeID),
    CONSTRAINT CHK_Response_Times
        CHECK (ArrivalTS IS NULL OR ArrivalTS >= DispatchTS)
);

/* INSTALLATION – hardware installs / upgrades */
CREATE TABLE sec.Installation (
    InstallationID INT IDENTITY(1,1) CONSTRAINT PK_Installation PRIMARY KEY,
    PropertyID     INT            NOT NULL,
    TechnicianID   INT            NOT NULL,
    InstallDate    DATE           NOT NULL,
    InstallType    NVARCHAR(50)   NOT NULL,  -- New / Upgrade / Repair
    Status         NVARCHAR(50)   NOT NULL,  -- Completed / Pending / Cancelled
    Notes          NVARCHAR(255),
    CONSTRAINT FK_Install_Property
        FOREIGN KEY (PropertyID)   REFERENCES sec.Property (PropertyID),
    CONSTRAINT FK_Install_Tech
        FOREIGN KEY (TechnicianID) REFERENCES sec.Employee (EmployeeID)
);

/* SUPPORT_TICKET – tech-support workflow */
CREATE TABLE sec.SupportTicket (
    TicketID      INT IDENTITY(1,1)  CONSTRAINT PK_SupportTicket PRIMARY KEY,
    ClientID      INT            NOT NULL,
    PropertyID    INT            NULL,
    OpenDate      DATETIME2      NOT NULL DEFAULT SYSUTCDATETIME(),
    CloseDate     DATETIME2      NULL,
    IssueDesc     NVARCHAR(255)  NOT NULL,
    Resolution    NVARCHAR(255)  NULL,
    TechnicianID  INT            NULL,
    CONSTRAINT FK_Ticket_Client
        FOREIGN KEY (ClientID)     REFERENCES sec.Client  (ClientID),
    CONSTRAINT FK_Ticket_Property
        FOREIGN KEY (PropertyID)   REFERENCES sec.Property(PropertyID),
    CONSTRAINT FK_Ticket_Technician
        FOREIGN KEY (TechnicianID) REFERENCES sec.Employee(EmployeeID)
);

/* INVOICE – accounts-receivable header */
CREATE TABLE sec.Invoice (
    InvoiceID    INT IDENTITY(1,1) CONSTRAINT PK_Invoice PRIMARY KEY,
    ClientID     INT              NOT NULL,
    InvoiceDate  DATE             NOT NULL DEFAULT GETDATE(),
    DueDate      DATE             NOT NULL,
    TotalAmount  DECIMAL(10,2)    NOT NULL,
    PaidDate     DATE             NULL,
    CONSTRAINT FK_Invoice_Client
        FOREIGN KEY (ClientID) REFERENCES sec.Client(ClientID)
);

/* INVOICE_ITEM – line items */
CREATE TABLE sec.InvoiceItem (
    InvoiceItemID INT IDENTITY(1,1) CONSTRAINT PK_InvoiceItem PRIMARY KEY,
    InvoiceID   INT            NOT NULL,
    Description NVARCHAR(255)  NOT NULL,
    Quantity    INT            NOT NULL CHECK (Quantity > 0),
    UnitPrice   DECIMAL(10,2)  NOT NULL,
    CONSTRAINT FK_Item_Invoice
        FOREIGN KEY (InvoiceID) REFERENCES sec.Invoice(InvoiceID)
);

/* PAYMENT – receipts */
CREATE TABLE sec.Payment (
    PaymentID   INT IDENTITY(1,1) CONSTRAINT PK_Payment PRIMARY KEY,
    InvoiceID   INT            NOT NULL,
    PaymentDate DATE           NOT NULL DEFAULT GETDATE(),
    Amount      DECIMAL(10,2)  NOT NULL CHECK (Amount > 0),
    Method      NVARCHAR(50),       -- EFT / Cash / Card
    CONSTRAINT FK_Payment_Invoice
        FOREIGN KEY (InvoiceID) REFERENCES sec.Invoice(InvoiceID)
);

/* COMMUNITY_CAMERA – cameras installed in public areas */
CREATE TABLE sec.CommunityCamera (
    CameraID      INT IDENTITY(1,1) CONSTRAINT PK_CommunityCamera PRIMARY KEY,
    CommunityID   INT            NOT NULL,
    LocationDesc  NVARCHAR(200)  NOT NULL,
    InstalledDate DATE           NOT NULL,
    Status        NVARCHAR(30)   NOT NULL, -- Active / Offline / Decommissioned
    CONSTRAINT FK_Camera_Community
        FOREIGN KEY (CommunityID) REFERENCES sec.Community(CommunityID)
);

/* CAMERA_INCIDENT – AI analytics (license-plate, loitering) */
CREATE TABLE sec.CameraIncident (
    IncidentID    BIGINT IDENTITY(1,1) CONSTRAINT PK_CameraIncident PRIMARY KEY,
    CameraID      INT            NOT NULL,
    IncidentTS    DATETIME2      NOT NULL,
    Description   NVARCHAR(255)  NOT NULL,
    FootageURL    NVARCHAR(255)  NULL,
    ReportedPolice BIT           NOT NULL DEFAULT 0,
    CONSTRAINT FK_Incident_Camera
        FOREIGN KEY (CameraID) REFERENCES sec.CommunityCamera(CameraID)
);

/* SLA_BREACH – optional audit table for trigger logging */
CREATE TABLE sec.SLA_Breach (
    BreachID   BIGINT IDENTITY(1,1) CONSTRAINT PK_SLA_Breach PRIMARY KEY,
    ResponseID BIGINT        NOT NULL,
    RecordedTS DATETIME2     NOT NULL DEFAULT SYSUTCDATETIME(),
    MinutesLate INT          NOT NULL,
    Notes       NVARCHAR(255),
    CONSTRAINT FK_Breach_Response
        FOREIGN KEY (ResponseID) REFERENCES sec.Response(ResponseID)
);


/*==============================================================
  NON-CLUSTERED  INDEXES   (5 in total)
  ==============================================================*/

/* 4.1 – already supplied – on event timestamp (frequent range scans) */
CREATE NONCLUSTERED INDEX IX_MonitoringEvent_EventTS
    ON sec.MonitoringEvent (EventTS);
GO

/* 4.2 – already supplied – on dispatch time for SLA dashboards */
CREATE NONCLUSTERED INDEX IX_Response_DispatchTS
    ON sec.Response (DispatchTS);
GO

/* 4.3 – filter for open tickets */
CREATE NONCLUSTERED INDEX IX_Ticket_Open
    ON sec.SupportTicket (CloseDate)
    WHERE CloseDate IS NULL;
GO

/* 4.4 – invoices by due date (used in arrears reports) */
CREATE NONCLUSTERED INDEX IX_Invoice_DueDate
    ON sec.Invoice (DueDate);
GO

/* 4.5 – look-ups of all properties for a given client */
CREATE NONCLUSTERED INDEX IX_Property_ClientID
    ON sec.Property (ClientID);
GO


/*==============================================================
  STORED  PROCEDURES   (5 in total)
  ==============================================================*/

/* inserts an alarm/CCTV event */
CREATE OR ALTER PROCEDURE sec.sp_LogMonitoringEvent
    @PropertyID INT,
    @EventType  NVARCHAR(50),
    @EventDesc  NVARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
	BEGIN TRY
		INSERT INTO sec.MonitoringEvent (PropertyID, EventTS, EventType, EventDesc)
		VALUES (@PropertyID, SYSUTCDATETIME(), @EventType, @EventDesc);
	END TRY
	BEGIN CATCH
		THROW;
	END CATCH
END;
GO

/* closes a support ticket */
CREATE OR ALTER PROCEDURE sec.sp_CloseTicket
    @TicketID     INT,
    @Resolution   NVARCHAR(255),
    @TechnicianID INT
AS
BEGIN
	BEGIN TRY
		UPDATE sec.SupportTicket
		  SET Resolution   = @Resolution,
			  TechnicianID = @TechnicianID,
			  CloseDate    = SYSUTCDATETIME()
		WHERE TicketID = @TicketID;
	END TRY
	BEGIN CATCH
		THROW;
	END CATCH
END;
GO

/* month-end billing: generate invoices for every active contract */
CREATE OR ALTER PROCEDURE sec.sp_BillMonthEnd
AS
BEGIN
    SET NOCOUNT ON;
	BEGIN TRY
		DECLARE @Today DATE = CAST(GETDATE() AS DATE);
		DECLARE @Due   DATE = DATEADD(DAY, 30, @Today);

		INSERT INTO sec.Invoice (ClientID, InvoiceDate, DueDate, TotalAmount)
		SELECT c.ClientID, @Today, @Due, c.MonthlyFee
		FROM   sec.Contract c
		WHERE  c.Status = 'Active';

		INSERT INTO sec.InvoiceItem (InvoiceID, Description, Quantity, UnitPrice)
		SELECT i.InvoiceID, st.Description, 1, i.TotalAmount
		FROM   sec.Invoice     i
		JOIN   sec.Contract    c  ON c.ClientID      = i.ClientID
		JOIN   sec.ServiceType st ON st.ServiceTypeID = c.ServiceTypeID
		WHERE  i.InvoiceDate = @Today;
	END TRY
	BEGIN CATCH
		THROW;
	END CATCH
END;
GO

/* client statement: running balance & last 12 invoices */
CREATE OR ALTER PROCEDURE sec.sp_ClientStatement
    @ClientID INT
AS
BEGIN
    SET NOCOUNT ON;
	BEGIN TRY
		WITH Bal AS (
			SELECT  i.InvoiceID,
					i.InvoiceDate,
					i.TotalAmount           AS Debit,
					ISNULL(SUM(p.Amount),0) AS Credit
			FROM    sec.Invoice i
			LEFT JOIN sec.Payment p ON p.InvoiceID = i.InvoiceID
			WHERE   i.ClientID = @ClientID
			GROUP  BY i.InvoiceID, i.InvoiceDate, i.TotalAmount
		)
		SELECT TOP (12)
			   InvoiceID,
			   InvoiceDate,
			   Debit,
			   Credit,
			   SUM(Debit - Credit) OVER (ORDER BY InvoiceDate
										 ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS RunningBalance
		FROM   Bal
		ORDER  BY InvoiceDate DESC;
	END TRY
	BEGIN CATCH
		THROW;
	END CATCH
END;
GO

/* add a payment and echo back remaining balance */
CREATE OR ALTER PROCEDURE sec.sp_AddPayment
    @InvoiceID   INT,
    @Amount      DECIMAL(10,2),
    @Method      NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
	BEGIN TRY
		INSERT INTO sec.Payment (InvoiceID, Amount, Method)
		VALUES (@InvoiceID, @Amount, @Method);

		SELECT Remaining = i.TotalAmount - ISNULL(
							   (SELECT SUM(Amount) FROM sec.Payment WHERE InvoiceID = @InvoiceID), 0)
		FROM   sec.Invoice i
		WHERE  i.InvoiceID = @InvoiceID;
	END TRY
	BEGIN CATCH
		THROW;
	END CATCH
END;
GO


/*==============================================================
  VIEWS   (6 in total)
  ==============================================================*/

/* active contracts (indexed if desired) */
CREATE OR ALTER VIEW sec.vw_ActiveContracts AS
SELECT c.ContractID, cl.Name AS ClientName, st.Description AS Service,
       c.StartDate, c.EndDate, c.MonthlyFee
FROM   sec.Contract c
JOIN   sec.Client   cl ON cl.ClientID      = c.ClientID
JOIN   sec.ServiceType st ON st.ServiceTypeID = c.ServiceTypeID
WHERE  c.Status = 'Active';
GO

/* avg response minutes per property (last 30 days) */
CREATE OR ALTER VIEW sec.vw_ResponsePerformance AS
SELECT  p.PropertyID,
        AVG(DATEDIFF(MINUTE, r.DispatchTS, r.ArrivalTS)) AS AvgMinutes
FROM    sec.Response       r
JOIN    sec.MonitoringEvent e ON e.EventID   = r.EventID
JOIN    sec.Property       p ON p.PropertyID = e.PropertyID
WHERE   e.EventTS >= DATEADD(DAY, -30, SYSUTCDATETIME())
GROUP  BY p.PropertyID;
GO

/* incident counts per community for current month */
CREATE OR ALTER VIEW sec.vw_CommunityIncidents
AS
SELECT  c.CommunityID,
        c.Name,
        COUNT(e.EventID) AS Incidents
FROM    sec.Community        c
JOIN    sec.Property         p ON p.CommunityID = c.CommunityID
JOIN    sec.MonitoringEvent  e ON e.PropertyID  = p.PropertyID
WHERE   MONTH(e.EventTS) = MONTH(GETDATE())
  AND   YEAR(e.EventTS)  = YEAR(GETDATE())
GROUP  BY c.CommunityID, c.Name;
GO

/* invoices >30 days with balance outstanding */
CREATE OR ALTER VIEW sec.vw_Arrears
AS
SELECT  i.InvoiceID,
        i.ClientID,
        DATEDIFF(DAY, i.DueDate, GETDATE()) AS DaysOverdue,
        i.TotalAmount - ISNULL(SUM(p.Amount),0) AS Balance
FROM    sec.Invoice i
LEFT JOIN sec.Payment p ON p.InvoiceID = i.InvoiceID
WHERE   i.PaidDate IS NULL
  AND   GETDATE() > DATEADD(DAY,30,i.DueDate)
GROUP  BY i.InvoiceID, i.ClientID, i.DueDate, i.TotalAmount;
GO

/* top 10 clients by YTD revenue */
CREATE OR ALTER VIEW sec.vw_TopClients
AS
SELECT  TOP (10)
        c.ClientID,
        c.Name,
        SUM(i.TotalAmount) AS RevenueYTD
FROM    sec.Client  c
JOIN    sec.Invoice i ON i.ClientID = c.ClientID
WHERE   YEAR(i.InvoiceDate) = YEAR(GETDATE())
GROUP  BY c.ClientID, c.Name
ORDER  BY RevenueYTD DESC;
GO

/* open technical tickets (extra) */
CREATE OR ALTER VIEW sec.vw_PendingTickets
AS
SELECT  t.TicketID,
        t.IssueDesc,
        t.OpenDate,
        cl.Name     AS ClientName,
        e.FirstName + ' ' + e.LastName AS Technician
FROM    sec.SupportTicket t
JOIN    sec.Client       cl ON cl.ClientID   = t.ClientID
LEFT JOIN sec.Employee   e  ON e.EmployeeID = t.TechnicianID
WHERE   t.CloseDate IS NULL;
GO


/*==============================================================
  TRIGGERS   (5 in total)
  ==============================================================*/

/* marks invoice as paid when cumulative payments ≥ total */
CREATE OR ALTER TRIGGER trg_PaymentPaidDate
ON sec.Payment
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE i
      SET PaidDate = ins.PaymentDate
    FROM sec.Invoice i
    JOIN inserted ins ON ins.InvoiceID = i.InvoiceID
    WHERE (SELECT SUM(Amount) FROM sec.Payment p WHERE p.InvoiceID = i.InvoiceID) >= i.TotalAmount
      AND i.PaidDate IS NULL;
END;
GO

/* SLA breach detector: >10 min arrival logs into separate table */
IF OBJECT_ID('sec.SLA_Breach','U') IS NULL
CREATE TABLE sec.SLA_Breach (
    BreachID   BIGINT IDENTITY(1,1) PRIMARY KEY,
    ResponseID BIGINT  NOT NULL,
    Minutes    INT     NOT NULL,
    LoggedTS   DATETIME2 DEFAULT SYSUTCDATETIME()
);
GO
CREATE OR ALTER TRIGGER trg_ResponseSLA
ON sec.Response
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO sec.SLA_Breach (ResponseID, MinutesLate)
    SELECT  i.ResponseID,
            DATEDIFF(MINUTE, i.DispatchTS, i.ArrivalTS)
    FROM    inserted i
    WHERE   DATEDIFF(MINUTE, i.DispatchTS, i.ArrivalTS) > 10;
END;
GO

/* auto-expire contracts when EndDate passes */
CREATE OR ALTER TRIGGER trg_AutoContractExpire
ON sec.Contract
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE c
      SET   Status = 'Expired'
    FROM   sec.Contract c
    WHERE  c.EndDate    IS NOT NULL
      AND  c.EndDate   < CAST(GETDATE() AS DATE)
      AND  c.Status     <> 'Expired';
END;
GO

/* default technician assignment: if ticket inserted with NULL TechnicianID */
CREATE OR ALTER TRIGGER trg_TicketAutoAssign
ON sec.SupportTicket
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    /* choose the least-busy technician (simple round-robin) */
    DECLARE @Technician INT =
       (SELECT TOP 1 e.EmployeeID
        FROM   sec.Employee e
        WHERE  e.Role = 'Technician'
        ORDER BY (SELECT COUNT(*) FROM sec.SupportTicket t
                  WHERE t.TechnicianID = e.EmployeeID
                    AND t.CloseDate IS NULL));
    UPDATE t
       SET  TechnicianID = @Technician
    FROM  sec.SupportTicket t
    JOIN  inserted i ON i.TicketID = t.TicketID
    WHERE t.TechnicianID IS NULL;
END;
GO

/* monitoring event description guard (no empty text) */
CREATE OR ALTER TRIGGER trg_EventSetDefaultDesc
ON sec.MonitoringEvent
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE me
       SET me.EventDesc = CONCAT(me.EventType, ' detected – details pending')
    FROM   sec.MonitoringEvent me
    JOIN   inserted i ON i.EventID = me.EventID
    WHERE  me.EventDesc IS NULL OR LTRIM(RTRIM(me.EventDesc)) = '';
END;
GO


/* ==================================================================================
  SECURITY - least-privilege application account
  ===================================================================================*/
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'maxsec_app')
    CREATE LOGIN maxsec_app WITH PASSWORD = 'MxS3c#2025!', CHECK_POLICY = ON;

-- Maping the login to a DB user with minimal rights
USE MaximumSecurity;
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'maxsec_app')
    CREATE USER maxsec_app FOR LOGIN maxsec_app;

-- Granting read/write but NOT ddl_admin
EXEC sp_addrolemember N'db_datareader', N'maxsec_app';
EXEC sp_addrolemember N'db_datawriter', N'maxsec_app';

/* Granting Access on Stored Procedure sp_LogMonitoringEvent */
GRANT EXECUTE ON sec.sp_LogMonitoringEvent TO maxsec_app;
GO




/* ===========================================================
   SAMPLE DATA
   ===========================================================*/

/*------------------------------------------------------------
  COMMUNITY
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Community ON;
INSERT INTO sec.Community (CommunityID, Name, Municipality) VALUES
 (1,'Brooklyn','Tshwane'), (2,'Hatfield','Tshwane'), (3,'Silver Lakes','Tshwane'),
 (4,'Menlyn','Tshwane'), (5,'Waterkloof','Tshwane'), (6,'Centurion','Tshwane'),
 (7,'Faerie Glen','Tshwane'), (8,'Erasmuskloof','Tshwane'), (9,'Lynnwood','Tshwane'),
 (10,'Groenkloof','Tshwane'), (11,'Sunnyside','Tshwane'), (12,'Arcadia','Tshwane'),
 (13,'Queenswood','Tshwane'), (14,'Garsfontein','Tshwane'), (15,'Wonderboom','Tshwane'),
 (16,'Montana','Tshwane'), (17,'Silverton','Tshwane'), (18,'Doornpoort','Tshwane'),
 (19,'Irene','Tshwane'), (20,'Eldoraigne','Tshwane'), (21,'The Reeds','Tshwane'),
 (22,'Valhalla','Tshwane'), (23,'Die Wilgers','Tshwane'), (24,'Moot','Tshwane'),
 (25,'Pretoria North','Tshwane'), (26,'Rietfontein','Tshwane'), (27,'Rosslyn','Tshwane'),
 (28,'Constantia Park','Tshwane'), (29,'Erasmia','Tshwane'), (30,'Rooihuiskraal','Tshwane');
SET IDENTITY_INSERT sec.Community OFF;
GO

/*------------------------------------------------------------
  CLIENT
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Client ON;
INSERT INTO sec.Client (ClientID, Name, ContactName, Phone, Email,
                        StreetAddress, City, Province, PostalCode, CreatedTS) VALUES
 (1,'Brooklyn Logistics','Sipho Nkosi','012-555-1001','sipho@brooklog.co.za','1 Jacaranda Ln','Pretoria','Gauteng','0181',GETDATE()),
 (2,'Hatfield Retail','Zanele Mokoena','012-555-1002','zanele@hatret.co.za','17 Maple Ave','Pretoria','Gauteng','0083',GETDATE()),
 (3,'Silver Lakes Estate HOA','Peter Smith','012-555-1003','peter@slhoa.org','99 Lakeshore Dr','Pretoria','Gauteng','0054',GETDATE()),
 (4,'Menlyn Towers','Mary Green','012-555-1004','mary@menlyntw.co.za','45 Garsfontein Rd','Pretoria','Gauteng','0063',GETDATE()),
 (5,'Waterkloof Villas','Thabo Dlamini','012-555-1005','thabo@wkvillas.co.za','32 Cypress St','Pretoria','Gauteng','0181',GETDATE()),
 (6,'Centurion Mall','Lerato Baloyi','012-555-1006','lerato@centmall.co.za','126 Lenchen Ave','Centurion','Gauteng','0157',GETDATE()),
 (7,'Faerie Glen Primary','Nomsa Mhlongo','012-555-1007','nomsa@fgps.ac.za','4 Unicorn St','Pretoria','Gauteng','0081',GETDATE()),
 (8,'Erasmuskloof Medical','Boitumelo Naidoo','012-555-1008','boitumelo@ekmed.co.za','210 Rigel Ave','Pretoria','Gauteng','0181',GETDATE()),
 (9,'Lynnwood Motors','Ruan Pretorius','012-555-1009','ruan@lynmot.co.za','280 Lynnwood Rd','Pretoria','Gauteng','0081',GETDATE()),
 (10,'Groenkloof Nature Hut','Johannes van der Walt','012-555-1010','jvdw@gnature.co.za','60 Groenkloof Rd','Pretoria','Gauteng','0181',GETDATE()),
 (11,'Sunnyside Flats BodyCorp','Anele Nkayi','012-555-1011','anele@sunnysidebc.co.za','12 Esselen St','Pretoria','Gauteng','0002',GETDATE()),
 (12,'Arcadia Consulting','Kabelo Kgomo','012-555-1012','kabelo@arcon.co.za','18 Arcadia St','Pretoria','Gauteng','0007',GETDATE()),
 (13,'Queenswood Foods','Eugene Pieterse','012-555-1013','eugene@qwfoods.co.za','9 Soutpansberg Rd','Pretoria','Gauteng','0087',GETDATE()),
 (14,'Garsfontein Manor','Dineo Gumede','012-555-1014','dineo@gfmanor.co.za','76 Atterbury Rd','Pretoria','Gauteng','0042',GETDATE()),
 (15,'Wonderboom Airport','Nomvula Mabena','012-555-1015','nomvula@wboomair.co.za','Old Warmbaths Rd','Pretoria','Gauteng','0182',GETDATE()),
 (16,'Montana Hospital','Brian Naidoo','012-555-1016','brian@montanahosp.co.za','Dr Swanepoel Rd','Pretoria','Gauteng','0182',GETDATE()),
 (17,'Silverton Engineering','Kevin Botha','012-555-1017','kevin@silvertoneng.co.za','300 Pretoria St','Pretoria','Gauteng','0184',GETDATE()),
 (18,'Doornpoort Fuel Depot','Candice Gumede','012-555-1018','candice@dpfuel.co.za','88 Airport Rd','Pretoria','Gauteng','0186',GETDATE()),
 (19,'Irene Dairy Farm','Paul Baloyi','012-555-1019','paul@irenedairy.co.za','Nelson Mandela Dr','Irene','Gauteng','0157',GETDATE()),
 (20,'Eldoraigne College','Zanele Dlamini','012-555-1020','zanele@eldo.edu','203 Willem Botha','Centurion','Gauteng','0157',GETDATE()),
 (21,'The Reeds Shopping Ctr','Nthabiseng Nkosi','012-555-1021','ntha@reedsctr.co.za','13 Panorama Rd','Centurion','Gauteng','0158',GETDATE()),
 (22,'Valhalla Sports Club','Sipho Mokoena','012-555-1022','sipho.val@vsc.org','7 Paul Kruger Rd','Centurion','Gauteng','0185',GETDATE()),
 (23,'Die Wilgers Clinic','Thandi Naidoo','012-555-1023','thandi@wilgersclinic.co.za','89 Rossouw St','Pretoria','Gauteng','0041',GETDATE()),
 (24,'Moot Scrap Metals','George Smith','012-555-1024','george@mootscrap.co.za','480 Steve Biko Rd','Pretoria','Gauteng','0082',GETDATE()),
 (25,'Pretoria North Panelbeaters','Patricia Nkosi','012-555-1025','pat@ptanorthpb.co.za','125 Brits Rd','Pretoria','Gauteng','0182',GETDATE()),
 (26,'Rietfontein Bakery','Zola Baloyi','012-555-1026','zola@rietbakery.co.za','10 Van Riebeeck St','Pretoria','Gauteng','0084',GETDATE()),
 (27,'Rosslyn Auto Parts','Johan Pretorius','012-555-1027','johan@rossautop.co.za','6 Sarel Baard','Rosslyn','Gauteng','0200',GETDATE()),
 (28,'Constantia Park HOA','Kagiso Mhlongo','012-555-1028','kagiso@cparkhoa.co.za','55 Constantia Ave','Pretoria','Gauteng','0185',GETDATE()),
 (29,'Erasmia Flea Market','Farida Naidoo','012-555-1029','farida@erasmiafm.co.za','1 Lotus St','Pretoria','Gauteng','0183',GETDATE()),
 (30,'Rooihuiskraal Museum','Chris Van Wyk','012-555-1030','chris@rhk-museum.org','20 Old Joburg Rd','Centurion','Gauteng','0154',GETDATE());
SET IDENTITY_INSERT sec.Client OFF;
GO

/*------------------------------------------------------------
  SERVICE_TYPE
  ------------------------------------------------------------*/
INSERT INTO sec.ServiceType (Description, IsMonthly, BaseRate) VALUES
 ('24 h Monitoring & Armed Response',1,750),
 ('CCTV Maintenance',1,350),
 ('Alarm Installation',0,2500),
 ('On-site Guarding (per guard)',1,9500),
 ('Panic App Subscription',1,99),
 ('Smart Analytics Upgrade',0,4800),
 ('Rapid Response Premium',1,1200),
 ('Off-site Video Verification',1,450),
 ('Fire System Maintenance',1,550),
 ('Access Control Install',0,7200),
 ('Intercom Service',1,180),
 ('Electric Fence Repair',0,3200),
 ('Guard Training Package',0,1500),
 ('Fleet Tracking',1,299),
 ('Drone Perimeter Sweep',1,1999),
 ('Bodycam Rental',1,400),
 ('LPR Camera Install',0,6800),
 ('Vault Monitoring',1,999),
 ('VIP Close Protection',1,12500),
 ('Remote Gate Control',1,350),
 ('Night Patrol Add-on',1,600),
 ('Panic Button Install',0,900),
 ('Security Audit',0,4500),
 ('Neighbourhood Watch Portal',1,250),
 ('Generator Check-up',0,1800),
 ('Key-Holding Service',1,150),
 ('Guard Dogs (per dog)',1,2200),
 ('Solar Alarm Kit',0,5600),
 ('Smart Lock Subscription',1,120),
 ('Temp Fence Hire',1,800);
GO

/*------------------------------------------------------------
  EMPLOYEE
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Employee ON;
INSERT INTO sec.Employee (EmployeeID, FirstName, LastName, Role, Phone, Email, HireDate) VALUES
 (1,'John','Nkosi','Responder','082-100-0001','john.n@maxsec.co.za','2021-03-01'),
 (2,'Lerato','Mokoena','Technician','082-100-0002','lerato.m@maxsec.co.za','2020-07-15'),
 (3,'Eugene','Smith','Responder','082-100-0003','eugene.s@maxsec.co.za','2022-01-05'),
 (4,'Thabo','Pretorius','Responder','082-100-0004','thabo.p@maxsec.co.za','2019-09-12'),
 (5,'Nomsa','Dlamini','Responder','082-100-0005','nomsa.d@maxsec.co.za','2023-02-20'),
 (6,'Peter','Botha','Responder','082-100-0006','peter.b@maxsec.co.za','2022-11-08'),
 (7,'Mary','Gumede','Responder','082-100-0007','mary.g@maxsec.co.za','2018-12-18'),
 (8,'Boitumelo','Naidoo','Responder','082-100-0008','boitumelo.n@maxsec.co.za','2019-06-25'),
 (9,'Ruan','Baloyi','Responder','082-100-0009','ruan.b@maxsec.co.za','2020-05-30'),
 (10,'Zanele','Kgomo','Responder','082-100-0010','zanele.k@maxsec.co.za','2019-08-11'),
 (11,'Sipho','Mhlongo','Responder','082-100-0011','sipho.m@maxsec.co.za','2021-10-02'),
 (12,'Kabelo','Pieterse','Responder','082-100-0012','kabelo.p@maxsec.co.za','2023-04-01'),
 (13,'Nthabiseng','Gumede','Responder','082-100-0013','nthabi.g@maxsec.co.za','2022-03-14'),
 (14,'Kevin','Pieterse','Responder','082-100-0014','kevin.p@maxsec.co.za','2020-07-19'),
 (15,'Patricia','Dlamini','Responder','082-100-0015','pat.d@maxsec.co.za','2021-01-23'),
 (16,'Candice','Nkosi','Technician','082-100-0016','candice.n@maxsec.co.za','2019-02-28'),
 (17,'Farida','Baloyi','Technician','082-100-0017','farida.b@maxsec.co.za','2020-09-09'),
 (18,'Paul','Pretorius','Technician','082-100-0018','paul.p@maxsec.co.za','2021-06-06'),
 (19,'Brian','Naidoo','Technician','082-100-0019','brian.n@maxsec.co.za','2018-11-03'),
 (20,'Chris','Smith','Technician','082-100-0020','chris.s@maxsec.co.za','2023-01-01'),
 (21,'George','Botha','Dispatcher','082-100-0021','george.b@maxsec.co.za','2017-10-10'),
 (22,'Zola','Mabena','Dispatcher','082-100-0022','zola.m@maxsec.co.za','2019-03-03'),
 (23,'Nomvula','Gumede','Dispatcher','082-100-0023','nomvula.g@maxsec.co.za','2020-12-12'),
 (24,'Johan','Pieterse','Dispatcher','082-100-0024','johan.p@maxsec.co.za','2018-08-18'),
 (25,'Kagiso','Mhlongo','Dispatcher','082-100-0025','kagiso.m@maxsec.co.za','2019-05-05'),
 (26,'Dineo','Baloyi','Technician','082-100-0026','dineo.b@maxsec.co.za','2022-09-09'),
 (27,'Boitumelo','Kgomo','Technician','082-100-0027','boitu.k@maxsec.co.za','2021-11-11'),
 (28,'Johannes','Nkosi','Technician','082-100-0028','johannes.n@maxsec.co.za','2020-04-04'),
 (29,'Zanele','Naidoo','Technician','082-100-0029','zanele.n@maxsec.co.za','2019-06-16'),
 (30,'Sipho','Pretorius','Technician','082-100-0030','sipho.p@maxsec.co.za','2023-03-03');
SET IDENTITY_INSERT sec.Employee OFF;
GO

/*------------------------------------------------------------
  PROPERTY  – one site per client, in its matching community
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Property ON;
INSERT INTO sec.Property (PropertyID, ClientID, CommunityID, AddressLine1,
                          GPSLat, GPSLong, Status) VALUES
 (1,1,1,'15 Jacaranda Ln',-25.755,28.192,'Active'),
 (2,2,2,'21 Maple Ave',-25.751,28.201,'Active'),
 (3,3,3,'4 Lakeshore Dr',-25.748,28.214,'Active'),
 (4,4,4,'57 Garsfontein Rd',-25.784,28.275,'Active'),
 (5,5,5,'12 Cypress St',-25.777,28.236,'Active'),
 (6,6,6,'126 Lenchen Ave',-25.859,28.188,'Active'),
 (7,7,7,'4 Unicorn St',-25.781,28.264,'Active'),
 (8,8,8,'210 Rigel Ave',-25.798,28.228,'Active'),
 (9,9,9,'280 Lynnwood Rd',-25.765,28.250,'Active'),
 (10,10,10,'60 Groenkloof Rd',-25.784,28.195,'Active'),
 (11,11,11,'12 Esselen St',-25.757,28.221,'Active'),
 (12,12,12,'18 Arcadia St',-25.743,28.217,'Active'),
 (13,13,13,'9 Soutpansberg Rd',-25.732,28.204,'Active'),
 (14,14,14,'76 Atterbury Rd',-25.782,28.284,'Active'),
 (15,15,15,'Old Warmbaths Rd',-25.650,28.188,'Active'),
 (16,16,16,'Dr Swanepoel Rd',-25.642,28.250,'Active'),
 (17,17,17,'300 Pretoria St',-25.738,28.289,'Active'),
 (18,18,18,'88 Airport Rd',-25.654,28.335,'Active'),
 (19,19,19,'Nelson Mandela Dr',-25.879,28.225,'Active'),
 (20,20,20,'203 Willem Botha',-25.885,28.149,'Active'),
 (21,21,21,'13 Panorama Rd',-25.887,28.164,'Active'),
 (22,22,22,'7 Paul Kruger Rd',-25.880,28.146,'Active'),
 (23,23,23,'89 Rossouw St',-25.770,28.326,'Active'),
 (24,24,24,'480 Steve Biko Rd',-25.732,28.208,'Active'),
 (25,25,25,'125 Brits Rd',-25.642,28.175,'Active'),
 (26,26,26,'10 Van Riebeeck St',-25.733,28.273,'Active'),
 (27,27,27,'6 Sarel Baard',-25.600,28.099,'Active'),
 (28,28,28,'55 Constantia Ave',-25.784,28.294,'Active'),
 (29,29,29,'1 Lotus St',-25.812,28.058,'Active'),
 (30,30,30,'20 Old Joburg Rd',-25.907,28.125,'Active');
SET IDENTITY_INSERT sec.Property OFF;
GO

/*------------------------------------------------------------
  CONTRACT
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Contract ON;
INSERT INTO sec.Contract (ContractID, ClientID, ServiceTypeID, StartDate,
                          EndDate, MonthlyFee, Status) VALUES
 (1,1,1,'2024-01-01',NULL,750,'Active'),
 (2,2,2,'2024-02-01',NULL,350,'Active'),
 (3,3,3,'2024-03-01',NULL,2500,'Active'),
 (4,4,4,'2024-04-01',NULL,9500,'Active'),
 (5,5,5,'2024-05-01',NULL,99,'Active'),
 (6,6,6,'2024-06-01',NULL,4800,'Active'),
 (7,7,7,'2024-07-01',NULL,1200,'Active'),
 (8,8,8,'2024-08-01',NULL,450,'Active'),
 (9,9,9,'2024-09-01',NULL,550,'Active'),
 (10,10,10,'2024-10-01',NULL,7200,'Active'),
 (11,11,11,'2024-11-01',NULL,180,'Active'),
 (12,12,12,'2024-12-01',NULL,3200,'Active'),
 (13,13,13,'2025-01-01',NULL,1500,'Active'),
 (14,14,14,'2025-02-01',NULL,299,'Active'),
 (15,15,15,'2025-03-01',NULL,1999,'Active'),
 (16,16,16,'2025-04-01',NULL,400,'Active'),
 (17,17,17,'2025-05-01',NULL,6800,'Active'),
 (18,18,18,'2025-06-01',NULL,999,'Active'),
 (19,19,19,'2025-07-01',NULL,12500,'Active'),
 (20,20,20,'2025-08-01',NULL,350,'Active'),
 (21,21,21,'2025-09-01',NULL,600,'Active'),
 (22,22,22,'2025-10-01',NULL,900,'Active'),
 (23,23,23,'2025-11-01',NULL,4500,'Active'),
 (24,24,24,'2025-12-01',NULL,250,'Active'),
 (25,25,25,'2026-01-01',NULL,1800,'Active'),
 (26,26,26,'2026-02-01',NULL,150,'Active'),
 (27,27,27,'2026-03-01',NULL,2200,'Active'),
 (28,28,28,'2026-04-01',NULL,5600,'Active'),
 (29,29,29,'2026-05-01',NULL,120,'Active'),
 (30,30,30,'2026-06-01',NULL,800,'Active');
SET IDENTITY_INSERT sec.Contract OFF;
GO

/*------------------------------------------------------------
  MONITORING_EVENT
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.MonitoringEvent ON;
INSERT INTO sec.MonitoringEvent (EventID, PropertyID, EventTS, EventType,
                                EventDesc, IsFalseAlarm) VALUES
 (1,1,DATEADD(hour,-1,GETDATE()),'Intrusion','Front door forced',0),
 (2,2,DATEADD(hour,-2,GETDATE()),'Panic','Silent panic button',0),
 (3,3,DATEADD(hour,-3,GETDATE()),'Fire','Smoke detected',0),
 (4,4,DATEADD(hour,-4,GETDATE()),'Camera-Spot','Person loitering',0),
 (5,5,DATEADD(hour,-5,GETDATE()),'Intrusion','Gate opened',1),
 (6,6,DATEADD(hour,-6,GETDATE()),'Intrusion','Warehouse motion',0),
 (7,7,DATEADD(hour,-7,GETDATE()),'Panic','Cashier panic',0),
 (8,8,DATEADD(hour,-8,GETDATE()),'Fire','Heat sensor',0),
 (9,9,DATEADD(hour,-9,GETDATE()),'Camera-Spot','Suspicious vehicle',0),
 (10,10,DATEADD(hour,-10,GETDATE()),'Intrusion','Window break',0),
 (11,11,DATEADD(hour,-11,GETDATE()),'Intrusion','Unauthorized entry',1),
 (12,12,DATEADD(hour,-12,GETDATE()),'Panic','Armed robbery',0),
 (13,13,DATEADD(hour,-13,GETDATE()),'Fire','Kitchen smoke',0),
 (14,14,DATEADD(hour,-14,GETDATE()),'Camera-Spot','Fence breach',0),
 (15,15,DATEADD(hour,-15,GETDATE()),'Intrusion','Hangar entry',0),
 (16,16,DATEADD(hour,-16,GETDATE()),'Panic','Nurse panic',0),
 (17,17,DATEADD(hour,-17,GETDATE()),'Fire','Server room smoke',0),
 (18,18,DATEADD(hour,-18,GETDATE()),'Camera-Spot','Person on runway',0),
 (19,19,DATEADD(hour,-19,GETDATE()),'Intrusion','Barn motion',0),
 (20,20,DATEADD(hour,-20,GETDATE()),'Intrusion','Lab door',0),
 (21,21,DATEADD(hour,-21,GETDATE()),'Panic','Shop panic',0),
 (22,22,DATEADD(hour,-22,GETDATE()),'Fire','Kitchen alarm',0),
 (23,23,DATEADD(hour,-23,GETDATE()),'Camera-Spot','Vehicle plates',0),
 (24,24,DATEADD(hour,-24,GETDATE()),'Intrusion','Yard movement',1),
 (25,25,DATEADD(hour,-25,GETDATE()),'Intrusion','Spray booth',0),
 (26,26,DATEADD(hour,-26,GETDATE()),'Panic','Bakery holdup',0),
 (27,27,DATEADD(hour,-27,GETDATE()),'Fire','Spray booth heat',0),
 (28,28,DATEADD(hour,-28,GETDATE()),'Camera-Spot','Gate loiter',0),
 (29,29,DATEADD(hour,-29,GETDATE()),'Intrusion','Stall motion',0),
 (30,30,DATEADD(hour,-30,GETDATE()),'Panic','Museum alarm',0);
SET IDENTITY_INSERT sec.MonitoringEvent OFF;
GO

/*------------------------------------------------------------
  RESPONSE
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Response ON;
INSERT INTO sec.Response (ResponseID, EventID, ResponderID, DispatchTS,
                          ArrivalTS, Outcome, Notes) VALUES
 (1,1,1,DATEADD(minute,-58,GETDATE()),DATEADD(minute,-49,GETDATE()),'Resolved','Suspect fled'),
 (2,2,2,DATEADD(minute,-118,GETDATE()),DATEADD(minute,-112,GETDATE()),'False Alarm','Staff error'),
 (3,3,3,DATEADD(minute,-178,GETDATE()),DATEADD(minute,-165,GETDATE()),'Resolved','Extinguisher used'),
 (4,4,4,DATEADD(minute,-238,GETDATE()),DATEADD(minute,-230,GETDATE()),'Resolved','Trespasser warned'),
 (5,5,5,DATEADD(minute,-298,GETDATE()),DATEADD(minute,-290,GETDATE()),'False Alarm','Wind'),
 (6,6,6,DATEADD(minute,-358,GETDATE()),DATEADD(minute,-350,GETDATE()),'Resolved','Suspect arrested'),
 (7,7,7,DATEADD(minute,-418,GETDATE()),DATEADD(minute,-405,GETDATE()),'Resolved','Cash secured'),
 (8,8,8,DATEADD(minute,-478,GETDATE()),DATEADD(minute,-470,GETDATE()),'Resolved','Faulty sensor'),
 (9,9,9,DATEADD(minute,-538,GETDATE()),DATEADD(minute,-528,GETDATE()),'Resolved','Vehicle gone'),
 (10,10,10,DATEADD(minute,-598,GETDATE()),DATEADD(minute,-585,GETDATE()),'Resolved','Window boarded'),
 (11,11,11,DATEADD(minute,-658,GETDATE()),DATEADD(minute,-648,GETDATE()),'False Alarm','Cat'),
 (12,12,12,DATEADD(minute,-718,GETDATE()),DATEADD(minute,-708,GETDATE()),'Resolved','Robbers fled'),
 (13,13,13,DATEADD(minute,-778,GETDATE()),DATEADD(minute,-765,GETDATE()),'Resolved','Fire out'),
 (14,14,14,DATEADD(minute,-838,GETDATE()),DATEADD(minute,-825,GETDATE()),'Resolved','Patched fence'),
 (15,15,15,DATEADD(minute,-898,GETDATE()),DATEADD(minute,-885,GETDATE()),'Resolved','Hangar secured'),
 (16,16,1,DATEADD(minute,-958,GETDATE()),DATEADD(minute,-948,GETDATE()),'Resolved','Patient safe'),
 (17,17,2,DATEADD(minute,-1018,GETDATE()),DATEADD(minute,-1005,GETDATE()),'Resolved','Server power off'),
 (18,18,3,DATEADD(minute,-1078,GETDATE()),DATEADD(minute,-1065,GETDATE()),'Resolved','No trespassers'),
 (19,19,4,DATEADD(minute,-1138,GETDATE()),DATEADD(minute,-1125,GETDATE()),'Resolved','Animals safe'),
 (20,20,5,DATEADD(minute,-1198,GETDATE()),DATEADD(minute,-1183,GETDATE()),'Resolved','Lab cleared'),
 (21,21,6,DATEADD(minute,-1258,GETDATE()),DATEADD(minute,-1244,GETDATE()),'Resolved','Shop locked'),
 (22,22,7,DATEADD(minute,-1318,GETDATE()),DATEADD(minute,-1300,GETDATE()),'Resolved','Fire drill'),
 (23,23,8,DATEADD(minute,-1378,GETDATE()),DATEADD(minute,-1365,GETDATE()),'Resolved','Car ID logged'),
 (24,24,9,DATEADD(minute,-1438,GETDATE()),DATEADD(minute,-1425,GETDATE()),'False Alarm','Dog'),
 (25,25,10,DATEADD(minute,-1498,GETDATE()),DATEADD(minute,-1485,GETDATE()),'Resolved','Spray booth locked'),
 (26,26,11,DATEADD(minute,-1558,GETDATE()),DATEADD(minute,-1544,GETDATE()),'Resolved','Holdup ended'),
 (27,27,12,DATEADD(minute,-1618,GETDATE()),DATEADD(minute,-1605,GETDATE()),'Resolved','Heat dissipated'),
 (28,28,13,DATEADD(minute,-1678,GETDATE()),DATEADD(minute,-1665,GETDATE()),'Resolved','Fence secure'),
 (29,29,14,DATEADD(minute,-1738,GETDATE()),DATEADD(minute,-1725,GETDATE()),'Resolved','Stall empty'),
 (30,30,15,DATEADD(minute,-1798,GETDATE()),DATEADD(minute,-1785,GETDATE()),'Resolved','Artefacts safe');
SET IDENTITY_INSERT sec.Response OFF;
GO

/*------------------------------------------------------------
  INSTALLATION
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Installation ON;
INSERT INTO sec.Installation (InstallationID, PropertyID, TechnicianID, InstallDate,
                              InstallType, Status, Notes) VALUES
 (1,1,16,'2024-01-15','New','Completed','8-camera kit'),
 (2,2,17,'2024-01-20','New','Completed','4-camera kit'),
 (3,3,18,'2024-02-02','Upgrade','Completed','Added beam sensors'),
 (4,4,19,'2024-02-14','New','Completed','Alarm & keypad'),
 (5,5,20,'2024-03-01','Upgrade','Completed','Firmware update'),
 (6,6,16,'2024-03-18','New','Completed','Fence energiser'),
 (7,7,17,'2024-04-05','New','Completed','Alarm panel'),
 (8,8,18,'2024-04-19','Upgrade','Completed','Battery replace'),
 (9,9,19,'2024-05-03','New','Completed','AI NVR install'),
 (10,10,20,'2024-05-21','New','Completed','Gate motor'),
 (11,11,16,'2024-06-10','New','Completed','Wireless sensors'),
 (12,12,17,'2024-06-25','Upgrade','Completed','Keypad swap'),
 (13,13,18,'2024-07-12','New','Completed','Smoke detectors'),
 (14,14,19,'2024-07-28','New','Completed','Electric fence'),
 (15,15,20,'2024-08-15','Upgrade','Completed','Panel reprogram'),
 (16,16,16,'2024-09-01','New','Completed','Nurse call'),
 (17,17,17,'2024-09-17','Upgrade','Completed','UPS install'),
 (18,18,18,'2024-10-04','New','Completed','Boom gate'),
 (19,19,19,'2024-10-20','New','Completed','Barn siren'),
 (20,20,20,'2024-11-07','Upgrade','Completed','Lab locks'),
 (21,21,16,'2024-11-25','New','Completed','Shop panic buttons'),
 (22,22,17,'2024-12-11','Upgrade','Completed','Smoke alarm test'),
 (23,23,18,'2024-12-27','New','Completed','ANPR camera'),
 (24,24,19,'2025-01-14','New','Completed','Yard infrared'),
 (25,25,20,'2025-01-30','Upgrade','Completed','Booth sensors'),
 (26,26,16,'2025-02-16','New','Completed','Bakery keypad'),
 (27,27,17,'2025-03-05','New','Completed','Paint booth cam'),
 (28,28,18,'2025-03-21','Upgrade','Completed','Gate optic'),
 (29,29,19,'2025-04-08','New','Completed','Bazaar alarm'),
 (30,30,20,'2025-04-22','New','Completed','Museum CCTV');
SET IDENTITY_INSERT sec.Installation OFF;
GO

/*------------------------------------------------------------
  SUPPORT_TICKET
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.SupportTicket ON;
INSERT INTO sec.SupportTicket (TicketID, ClientID, PropertyID, OpenDate, CloseDate,
                               IssueDesc, Resolution, TechnicianID) VALUES
 (1,1,1,'2025-03-01',NULL,'Camera 1 offline',NULL,16),
 (2,2,2,'2025-03-02','2025-03-03','Alarm false triggers','Sensor replaced',17),
 (3,3,3,'2025-03-04',NULL,'Beam sensor faulty',NULL,18),
 (4,4,4,'2025-03-05','2025-03-06','Keypad beeping','Battery swapped',19),
 (5,5,5,'2025-03-07',NULL,'Gate motor noise',NULL,20),
 (6,6,6,'2025-03-08','2025-03-10','Fence low voltage','Re-earthed',16),
 (7,7,7,'2025-03-11',NULL,'Camera blurry',NULL,17),
 (8,8,8,'2025-03-12','2025-03-13','Panel tamper','Screw tightened',18),
 (9,9,9,'2025-03-14',NULL,'NVR reboot loop',NULL,19),
 (10,10,10,'2025-03-15','2025-03-16','False alarm 2 am','Sensitivity tuned',20),
 (11,11,11,'2025-03-17',NULL,'Sensor low battery',NULL,16),
 (12,12,12,'2025-03-18','2025-03-19','Keypad frozen','Firmware reflashed',17),
 (13,13,13,'2025-03-20',NULL,'Smoke detector chirp',NULL,18),
 (14,14,14,'2025-03-21','2025-03-22','Fence short','Branch cleared',19),
 (15,15,15,'2025-03-23',NULL,'Sirens intermittent',NULL,20),
 (16,16,16,'2025-03-24','2025-03-25','Panic button stuck','Replaced',16),
 (17,17,17,'2025-03-26',NULL,'UPS battery fail',NULL,17),
 (18,18,18,'2025-03-27','2025-03-29','Boom gate offline','Relay replaced',18),
 (19,19,19,'2025-03-29',NULL,'Barn siren silent',NULL,19),
 (20,20,20,'2025-03-30','2025-03-31','Lab lock jammed','Lubricated',20),
 (21,21,21,'2025-04-01',NULL,'Shop keypad fault',NULL,16),
 (22,22,22,'2025-04-02','2025-04-03','Smoke alarm beeping','Silenced',17),
 (23,23,23,'2025-04-04',NULL,'ANPR misreads',NULL,18),
 (24,24,24,'2025-04-05','2025-04-06','IR beam misalign','Realigned',19),
 (25,25,25,'2025-04-07',NULL,'Paint booth cam haze',NULL,20),
 (26,26,26,'2025-04-08','2025-04-09','Bakery keypad fail','PCB changed',16),
 (27,27,27,'2025-04-10',NULL,'Booth cam off',NULL,17),
 (28,28,28,'2025-04-11','2025-04-12','Gate optic dirty','Cleaned',18),
 (29,29,29,'2025-04-13',NULL,'Stall PIR fail',NULL,19),
 (30,30,30,'2025-04-14','2025-04-15','CCTV blackout','Fuse replaced',20);
SET IDENTITY_INSERT sec.SupportTicket OFF;
GO

/*------------------------------------------------------------
  INVOICE
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Invoice ON;
INSERT INTO sec.Invoice (InvoiceID, ClientID, InvoiceDate, DueDate,
                         TotalAmount, PaidDate) VALUES
 (1,1,'2025-02-28','2025-03-30',750,'2025-03-05'),
 (2,2,'2025-02-28','2025-03-30',350,'2025-03-10'),
 (3,3,'2025-02-28','2025-03-30',2500,NULL),
 (4,4,'2025-02-28','2025-03-30',9500,NULL),
 (5,5,'2025-02-28','2025-03-30',99,'2025-03-02'),
 (6,6,'2025-02-28','2025-03-30',4800,NULL),
 (7,7,'2025-02-28','2025-03-30',1200,'2025-03-08'),
 (8,8,'2025-02-28','2025-03-30',450,'2025-03-09'),
 (9,9,'2025-02-28','2025-03-30',550,NULL),
 (10,10,'2025-02-28','2025-03-30',7200,NULL),
 (11,11,'2025-02-28','2025-03-30',180,'2025-03-01'),
 (12,12,'2025-02-28','2025-03-30',3200,NULL),
 (13,13,'2025-02-28','2025-03-30',1500,'2025-03-12'),
 (14,14,'2025-02-28','2025-03-30',299,NULL),
 (15,15,'2025-02-28','2025-03-30',1999,NULL),
 (16,16,'2025-02-28','2025-03-30',400,'2025-03-06'),
 (17,17,'2025-02-28','2025-03-30',6800,NULL),
 (18,18,'2025-02-28','2025-03-30',999,NULL),
 (19,19,'2025-02-28','2025-03-30',12500,NULL),
 (20,20,'2025-02-28','2025-03-30',350,'2025-03-03'),
 (21,21,'2025-02-28','2025-03-30',600,NULL),
 (22,22,'2025-02-28','2025-03-30',900,'2025-03-04'),
 (23,23,'2025-02-28','2025-03-30',4500,NULL),
 (24,24,'2025-02-28','2025-03-30',250,'2025-03-02'),
 (25,25,'2025-02-28','2025-03-30',1800,NULL),
 (26,26,'2025-02-28','2025-03-30',150,'2025-03-01'),
 (27,27,'2025-02-28','2025-03-30',2200,NULL),
 (28,28,'2025-02-28','2025-03-30',5600,NULL),
 (29,29,'2025-02-28','2025-03-30',120,'2025-03-07'),
 (30,30,'2025-02-28','2025-03-30',800,NULL);
SET IDENTITY_INSERT sec.Invoice OFF;
GO

/*------------------------------------------------------------
  INVOICE_ITEM
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.InvoiceItem ON;
INSERT INTO sec.InvoiceItem (InvoiceItemID, InvoiceID, Description,
                             Quantity, UnitPrice) VALUES
 (1,1,'24h Monitoring',1,750),(2,2,'CCTV Maintenance',1,350),
 (3,3,'Alarm Installation',1,2500),(4,4,'On-site Guarding',1,9500),
 (5,5,'Panic App',1,99),(6,6,'Analytics Upgrade',1,4800),
 (7,7,'Rapid Response',1,1200),(8,8,'Video Verification',1,450),
 (9,9,'Fire Maint',1,550),(10,10,'Access Control',1,7200),
 (11,11,'Intercom Service',1,180),(12,12,'Fence Repair',1,3200),
 (13,13,'Guard Training',1,1500),(14,14,'Fleet Tracking',1,299),
 (15,15,'Drone Sweep',1,1999),(16,16,'Bodycam Rental',1,400),
 (17,17,'LPR Install',1,6800),(18,18,'Vault Monitoring',1,999),
 (19,19,'VIP Close Protection',1,12500),(20,20,'Remote Gate Control',1,350),
 (21,21,'Night Patrol',1,600),(22,22,'Panic Button Install',1,900),
 (23,23,'Security Audit',1,4500),(24,24,'Neighborhood Portal',1,250),
 (25,25,'Generator Check',1,1800),(26,26,'Key-holding',1,150),
 (27,27,'Guard Dogs',1,2200),(28,28,'Solar Alarm Kit',1,5600),
 (29,29,'Smart Lock Sub',1,120),(30,30,'Temp Fence Hire',1,800);
SET IDENTITY_INSERT sec.InvoiceItem OFF;
GO

/*------------------------------------------------------------
  PAYMENT  
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.Payment ON;
INSERT INTO sec.Payment (PaymentID, InvoiceID, PaymentDate, Amount, Method) VALUES
 (1,1,'2025-03-05',750,'EFT'),
 (2,2,'2025-03-10',350,'Card'),
 (3,5,'2025-03-02',99,'Cash'),
 (4,7,'2025-03-08',1200,'EFT'),
 (5,8,'2025-03-09',450,'EFT'),
 (6,11,'2025-03-01',180,'EFT'),
 (7,13,'2025-03-12',1500,'EFT'),
 (8,16,'2025-03-06',400,'Card'),
 (9,20,'2025-03-03',350,'EFT'),
 (10,22,'2025-03-04',900,'Card'),
 (11,24,'2025-03-02',250,'Cash'),
 (12,26,'2025-03-01',150,'EFT'),
 (13,29,'2025-03-07',120,'EFT'),
 (14,3,'2025-03-25',1250,'Part-EFT'),
 (15,3,'2025-03-30',1250,'Part-EFT'),
 (16,4,'2025-04-01',4750,'Part-EFT'),
 (17,4,'2025-04-15',4750,'Part-EFT'),
 (18,6,'2025-04-10',4800,'EFT'),
 (19,9,'2025-04-05',550,'EFT'),
 (20,10,'2025-04-20',7200,'EFT'),
 (21,12,'2025-04-12',3200,'EFT'),
 (22,14,'2025-04-18',299,'EFT'),
 (23,15,'2025-04-22',1999,'EFT'),
 (24,17,'2025-04-25',6800,'EFT'),
 (25,18,'2025-04-28',999,'EFT'),
 (26,19,'2025-05-01',6250,'Part-EFT'),
 (27,19,'2025-05-15',6250,'Part-EFT'),
 (28,21,'2025-05-05',600,'EFT'),
 (29,23,'2025-05-10',4500,'EFT'),
 (30,27,'2025-05-15',2200,'EFT');
SET IDENTITY_INSERT sec.Payment OFF;
GO

/*------------------------------------------------------------
  COMMUNITY_CAMERA
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.CommunityCamera ON;
INSERT INTO sec.CommunityCamera (CameraID, CommunityID, LocationDesc,
                                 InstalledDate, Status) VALUES
 (1,1,'Gate A','2024-09-01','Active'),
 (2,2,'Corner Maple & Park','2024-09-02','Active'),
 (3,3,'Clubhouse','2024-09-03','Active'),
 (4,4,'North Gate','2024-09-04','Active'),
 (5,5,'South Fence','2024-09-05','Active'),
 (6,6,'Mall Loading Bay','2024-09-06','Active'),
 (7,7,'Playground','2024-09-07','Active'),
 (8,8,'Rigel Entrance','2024-09-08','Active'),
 (9,9,'Service Lane','2024-09-09','Active'),
 (10,10,'Reserve Carpark','2024-09-10','Active'),
 (11,11,'Esselen St','2024-09-11','Active'),
 (12,12,'Embassy Gate','2024-09-12','Active'),
 (13,13,'Delivery Yard','2024-09-13','Active'),
 (14,14,'Atterbury Crossing','2024-09-14','Active'),
 (15,15,'Runway South','2024-09-15','Active'),
 (16,16,'ER Entrance','2024-09-16','Active'),
 (17,17,'Rear Alley','2024-09-17','Active'),
 (18,18,'Fuel Depot Exit','2024-09-18','Active'),
 (19,19,'Dairy Storefront','2024-09-19','Active'),
 (20,20,'College Gate','2024-09-20','Active'),
 (21,21,'Panorama Rd','2024-09-21','Active'),
 (22,22,'Sports Field','2024-09-22','Active'),
 (23,23,'Clinic Parking','2024-09-23','Active'),
 (24,24,'Scrap Yard','2024-09-24','Active'),
 (25,25,'Panelbeaters Front','2024-09-25','Active'),
 (26,26,'Bakery Backdoor','2024-09-26','Active'),
 (27,27,'Auto Parts Dock','2024-09-27','Active'),
 (28,28,'Constantia Boom','2024-09-28','Active'),
 (29,29,'Market Square','2024-09-29','Active'),
 (30,30,'Museum Courtyard','2024-09-30','Active');
SET IDENTITY_INSERT sec.CommunityCamera OFF;
GO

/*------------------------------------------------------------
  CAMERA_INCIDENT
  ------------------------------------------------------------*/
SET IDENTITY_INSERT sec.CameraIncident ON;
INSERT INTO sec.CameraIncident (IncidentID, CameraID, IncidentTS, Description,
                                FootageURL, ReportedPolice) VALUES
 (1,1,DATEADD(minute,-10,GETDATE()),'Vehicle tail-gating','https://cdn.maxsec.co.za/1.mp4',1),
 (2,2,DATEADD(minute,-30,GETDATE()),'Loitering','https://cdn.maxsec.co.za/2.mp4',0),
 (3,3,DATEADD(minute,-50,GETDATE()),'Package drop','https://cdn.maxsec.co.za/3.mp4',0),
 (4,4,DATEADD(minute,-70,GETDATE()),'Trespasser','https://cdn.maxsec.co.za/4.mp4',1),
 (5,5,DATEADD(minute,-90,GETDATE()),'Fence jump','https://cdn.maxsec.co.za/5.mp4',1),
 (6,6,DATEADD(minute,-110,GETDATE()),'Suspicious truck','https://cdn.maxsec.co.za/6.mp4',1),
 (7,7,DATEADD(minute,-130,GETDATE()),'After-hours entry','https://cdn.maxsec.co.za/7.mp4',0),
 (8,8,DATEADD(minute,-150,GETDATE()),'Gate forced','https://cdn.maxsec.co.za/8.mp4',1),
 (9,9,DATEADD(minute,-170,GETDATE()),'Illegal dumping','https://cdn.maxsec.co.za/9.mp4',0),
 (10,10,DATEADD(minute,-190,GETDATE()),'Poacher sign','https://cdn.maxsec.co.za/10.mp4',0),
 (11,11,DATEADD(minute,-210,GETDATE()),'Mugging','https://cdn.maxsec.co.za/11.mp4',1),
 (12,12,DATEADD(minute,-230,GETDATE()),'Fence climbing','https://cdn.maxsec.co.za/12.mp4',1),
 (13,13,DATEADD(minute,-250,GETDATE()),'Truck idling','https://cdn.maxsec.co.za/13.mp4',0),
 (14,14,DATEADD(minute,-270,GETDATE()),'Hole in fence','https://cdn.maxsec.co.za/14.mp4',1),
 (15,15,DATEADD(minute,-290,GETDATE()),'Runway trespass','https://cdn.maxsec.co.za/15.mp4',1),
 (16,16,DATEADD(minute,-310,GETDATE()),'Ambulance theft','https://cdn.maxsec.co.za/16.mp4',1),
 (17,17,DATEADD(minute,-330,GETDATE()),'Back-alley deal','https://cdn.maxsec.co.za/17.mp4',0),
 (18,18,DATEADD(minute,-350,GETDATE()),'Fuel siphon','https://cdn.maxsec.co.za/18.mp4',1),
 (19,19,DATEADD(minute,-370,GETDATE()),'Milk theft','https://cdn.maxsec.co.za/19.mp4',0),
 (20,20,DATEADD(minute,-390,GETDATE()),'Gate left open','https://cdn.maxsec.co.za/20.mp4',0),
 (21,21,DATEADD(minute,-410,GETDATE()),'Shop smash-n-grab','https://cdn.maxsec.co.za/21.mp4',1),
 (22,22,DATEADD(minute,-430,GETDATE()),'Arson attempt','https://cdn.maxsec.co.za/22.mp4',1),
 (23,23,DATEADD(minute,-450,GETDATE()),'Plate capture','https://cdn.maxsec.co.za/23.mp4',0),
 (24,24,DATEADD(minute,-470,GETDATE()),'Metal theft','https://cdn.maxsec.co.za/24.mp4',0),
 (25,25,DATEADD(minute,-490,GETDATE()),'Vehicle vandalism','https://cdn.maxsec.co.za/25.mp4',1),
 (26,26,DATEADD(minute,-510,GETDATE()),'Backdoor entry','https://cdn.maxsec.co.za/26.mp4',0),
 (27,27,DATEADD(minute,-530,GETDATE()),'Parts pick-up','https://cdn.maxsec.co.za/27.mp4',0),
 (28,28,DATEADD(minute,-550,GETDATE()),'Gate forced','https://cdn.maxsec.co.za/28.mp4',1),
 (29,29,DATEADD(minute,-570,GETDATE()),'Pick-pocket','https://cdn.maxsec.co.za/29.mp4',1),
 (30,30,DATEADD(minute,-590,GETDATE()),'Artwork vandal','https://cdn.maxsec.co.za/30.mp4',1);
SET IDENTITY_INSERT sec.CameraIncident OFF;
GO

/*----------------------------------------------------------
  SLA_BREACH  – derive rows from existing Responses
  Inserts only if a row for that ResponseID does NOT exist
  ----------------------------------------------------------*/
INSERT INTO sec.SLA_Breach (ResponseID, RecordedTS, MinutesLate, Notes)
SELECT  r.ResponseID,
        SYSUTCDATETIME(),
        DATEDIFF(MINUTE, r.DispatchTS, r.ArrivalTS),
        'Sample late arrival'
FROM    sec.Response r
WHERE   DATEDIFF(MINUTE, r.DispatchTS, r.ArrivalTS) > 10
  AND   NOT EXISTS (SELECT 1
                    FROM   sec.SLA_Breach b
                    WHERE  b.ResponseID = r.ResponseID);
GO



/* ===========================================================
   FULL BACKUP – written to local folder
   ===========================================================*/

BACKUP DATABASE MaximumSecurity
  TO DISK = 'C:\SQLBackups\MaximumSecurity_Initial.bak'
  WITH INIT,                    -- overwrite if the file is already there
       FORMAT,                  -- start a new media set
       NAME = 'MaximumSecurity Initial Seed';
GO