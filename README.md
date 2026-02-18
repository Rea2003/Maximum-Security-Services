# Maximum Security Services Database Project


## Overview

This project establishes a centralized relational database for **Maximum Security Services** to replace fragmented manual systems. It unifies operational, billing, and technical data to improve dispatch speed and ensure POPIA/PSIRA compliance.

## Key Features

* **Unified Operations**: Manages client registers, incident logs, and technical job cards.


* **Automated Billing**: Stored procedure `sp_BillMonthEnd` generates monthly invoices and line items.


* **SLA Tracking**: A trigger (`trg_ResponseSLA`) automatically logs breaches for response times exceeding 10 minutes.


* **Advanced Analytics**: Custom views for arrears, response performance, and top-revenue clients.



## Database Architecture

The system utilizes a **3rd Normal Form (3NF)** design to eliminate data redundancy:

* **1NF**: Atomic attributes and unique rows.

* **2NF**: Removal of partial dependencies (e.g., separating employee data).

* **3NF**: Removal of transitive dependencies (e.g., separating client info from property data).



## Technical Stack

* **RDBMS**: SQL Server 2022 Express.


* **Security**: TDE encryption, TLS, and Row-level security.


* **Backup**: Nightly full, 4-hourly differential, and 15-minute log backups.



## Contributors

* Anele Nkayi, Tristan Roets, Reabetswe Matake, and Dillon Wolmarans.



---


