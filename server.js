const express = require('express');
const bodyParser = require('body-parser');
const sqlite3 = require('sqlite3').verbose();
const { v4: uuidv4 } = require('uuid');
const fs = require('fs');

const app = express();
const PORT = 3000;

// =============================================================================
// CONFIGURATION - CHANGE THESE VALUES FOR YOUR ENVIRONMENT
// =============================================================================
const VALID_USER = 'uccx';
const VALID_PASS = 'Callback2026!';
const DB_PATH = 'C:\\uccxcallbackapi\\callbacks.db';

// =============================================================================
// MIDDLEWARE
// =============================================================================
app.use(bodyParser.json());
app.use(bodyParser.urlencoded({ extended: true }));

// =============================================================================
// DATABASE SETUP
// =============================================================================
const db = new sqlite3.Database(DB_PATH);

db.serialize(() => {
    db.run(`CREATE TABLE IF NOT EXISTS callbacks (
        id TEXT PRIMARY KEY,
        phoneNumber TEXT NOT NULL,
        ani TEXT,
        campaign TEXT NOT NULL,
        callbackDateTime TEXT,
        customerName TEXT,
        callReason TEXT,
        source TEXT,
        status TEXT DEFAULT 'PENDING',
        createdAt DATETIME DEFAULT CURRENT_TIMESTAMP,
        processedAt DATETIME
    )`);
});

// =============================================================================
// AUTHENTICATION MIDDLEWARE (Basic Auth)
// =============================================================================
function validateBasicAuth(req, res, next) {
    const authHeader = req.headers['authorization'];

    if (!authHeader || !authHeader.startsWith('Basic ')) {
        return res.status(401).json({ error: 'Unauthorized - Basic auth required' });
    }

    const base64Credentials = authHeader.split(' ')[1];
    const credentials = Buffer.from(base64Credentials, 'base64').toString('ascii');
    const [username, password] = credentials.split(':');

    if (username !== VALID_USER || password !== VALID_PASS) {
        return res.status(401).json({ error: 'Invalid credentials' });
    }

    next();
}

// =============================================================================
// HEALTH CHECK (No Auth Required)
// =============================================================================
app.get('/health', (req, res) => {
    res.status(200).json({ 
        status: 'OK', 
        timestamp: new Date().toISOString(),
        database: DB_PATH
    });
});

// =============================================================================
// ADD CALLBACK - Used by UCCX IVR via query parameters (GET)
// =============================================================================
app.get('/api/callbacks/add', validateBasicAuth, (req, res) => {
    const {
        phoneNumber,
        ani,
        campaign,
        callbackDateTime,
        customerName,
        callReason,
        source
    } = req.query;

    // Validation
    if (!phoneNumber || !campaign) {
        return res.status(400).json({ 
            error: 'phoneNumber and campaign are required' 
        });
    }

    const id = uuidv4();

    const sql = `INSERT INTO callbacks 
        (id, phoneNumber, ani, campaign, callbackDateTime, customerName, callReason, source) 
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)`;

    db.run(sql, [id, phoneNumber, ani || null, campaign, callbackDateTime || null, customerName || null, callReason || null, source || 'UCCX_IVR'], function(err) {
        if (err) {
            console.error('[' + new Date().toISOString() + '] Database error:', err);
            return res.status(500).json({ error: 'Failed to store callback' });
        }

        console.log('[' + new Date().toISOString() + '] Callback stored: ' + phoneNumber + ' -> ' + campaign);

        res.status(201).json({
            success: true,
            id: id,
            message: 'Callback scheduled successfully'
        });
    });
});

// =============================================================================
// LIST ALL CALLBACKS (Admin/Review)
// =============================================================================
app.get('/api/callbacks', validateBasicAuth, (req, res) => {
    db.all("SELECT * FROM callbacks ORDER BY createdAt DESC LIMIT 100", [], (err, rows) => {
        if (err) {
            return res.status(500).json({ error: err.message });
        }
        res.json(rows);
    });
});

// =============================================================================
// EXPORT PENDING CALLBACKS AS CSV - Used by UCCX Scheduled Import
// =============================================================================
app.get('/api/callbacks/export.csv', validateBasicAuth, (req, res) => {
    const { campaign } = req.query;

    if (!campaign) {
        return res.status(400).json({ error: 'campaign query parameter required' });
    }

    db.all(`SELECT phoneNumber as Phone1, customerName as FirstName, 
            id as AccountNumber, callbackDateTime as DialTime 
            FROM callbacks 
            WHERE campaign = ? AND status = 'PENDING'`, [campaign], (err, rows) => {

        if (err) {
            return res.status(500).json({ error: err.message });
        }

        // UCCX CSV format: Account Number, First Name, Last Name, Phone1, Phone2, Phone3, Dial Time
        let csv = 'Account Number,First Name,Last Name,Phone1,Phone2,Phone3,Dial Time\n';

        rows.forEach(row => {
            const dialTime = row.DialTime 
                ? new Date(row.DialTime).toLocaleTimeString('en-US', {hour12: false, hour: '2-digit', minute: '2-digit'}) 
                : '';
            csv += (row.AccountNumber || '') + ',' + (row.FirstName || '') + ',,' + (row.Phone1 || '') + ',,,' + dialTime + '\n';
        });

        // Mark these as IMPORTED so they don't get re-imported
        const ids = rows.map(r => r.AccountNumber).filter(Boolean);
        if (ids.length > 0) {
            const placeholders = ids.map(() => '?').join(',');
            db.run('UPDATE callbacks SET status = \'IMPORTED\' WHERE id IN (' + placeholders + ')', ids);
        }

        res.setHeader('Content-Type', 'text/csv');
        res.setHeader('Content-Disposition', 'attachment; filename="callbacks.csv"');
        res.send(csv);
    });
});

// =============================================================================
// UPDATE CALLBACK STATUS
// =============================================================================
app.put('/api/callbacks/:id/status', validateBasicAuth, (req, res) => {
    const id = req.params.id;
    const { status } = req.body;

    db.run("UPDATE callbacks SET status = ?, processedAt = CURRENT_TIMESTAMP WHERE id = ?", 
        [status, id], function(err) {
        if (err) return res.status(500).json({ error: err.message });
        res.json({ updated: this.changes });
    });
});

// =============================================================================
// START SERVER
// =============================================================================
app.listen(PORT, '0.0.0.0', () => {
    console.log('UCCX Callback Middleware running on port ' + PORT);
    console.log('Database: ' + DB_PATH);
    console.log('Health:   http://localhost:' + PORT + '/health');
    console.log('API:      http://localhost:' + PORT + '/api/callbacks');
});
