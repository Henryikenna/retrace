package com.retrace.app.tracking

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import androidx.core.database.sqlite.transaction

data class TrailRow(
    val id: String,
    val name: String,
    val status: String,
    val startedAt: Long,
    val endedAt: Long?,
    val startLatitude: Double?,
    val startLongitude: Double?,
    val distanceMeters: Double,
    val returnStartedAt: Long?,
    val returnFromSequence: Int?,
)

data class PointRow(
    val id: String,
    val trailId: String,
    val sequence: Int,
    val latitude: Double,
    val longitude: Double,
    val accuracy: Double?,
    val speed: Double?,
    val bearing: Double?,
    val recordedAt: Long,
    val accepted: Boolean,
    val rejectReason: String?,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "trailId" to trailId,
        "sequence" to sequence,
        "latitude" to latitude,
        "longitude" to longitude,
        "accuracy" to accuracy,
        "speed" to speed,
        "bearing" to bearing,
        "recordedAt" to recordedAt,
        "accepted" to accepted,
        "rejectReason" to rejectReason,
    )
}

/** A spot the user marked on a trail, such as "Blue gate". */
data class LandmarkRow(
    val id: String,
    val trailId: String,
    /** 1, 2, 3… per trail, in the order they were added; never reused while higher ones exist. */
    val number: Int,
    val note: String?,
    val latitude: Double,
    val longitude: Double,
    val accuracy: Double?,
    val createdAt: Long,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "trailId" to trailId,
        "number" to number,
        "note" to note,
        "latitude" to latitude,
        "longitude" to longitude,
        "accuracy" to accuracy,
        "createdAt" to createdAt,
    )
}

/**
 * The single owner of Retrace's local database.
 *
 * Both the tracking service and the Flutter method channel go through this
 * one instance, so there is exactly one SQLite connection pool and no
 * cross-library locking problems. Flutter reads data through the channel.
 */
class TrailDatabase private constructor(context: Context) :
    SQLiteOpenHelper(context, DATABASE_NAME, null, DATABASE_VERSION) {

    init {
        setWriteAheadLoggingEnabled(true)
    }

    override fun onConfigure(db: SQLiteDatabase) {
        db.setForeignKeyConstraintsEnabled(true)
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE trails (
                id TEXT PRIMARY KEY NOT NULL,
                name TEXT NOT NULL,
                status TEXT NOT NULL,
                started_at INTEGER NOT NULL,
                ended_at INTEGER,
                start_latitude REAL,
                start_longitude REAL,
                distance_meters REAL NOT NULL DEFAULT 0,
                return_started_at INTEGER,
                return_from_sequence INTEGER,
                created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL(
            """
            CREATE TABLE trail_points (
                id TEXT PRIMARY KEY NOT NULL,
                trail_id TEXT NOT NULL REFERENCES trails(id) ON DELETE CASCADE,
                sequence_number INTEGER NOT NULL,
                latitude REAL NOT NULL,
                longitude REAL NOT NULL,
                accuracy REAL,
                speed REAL,
                bearing REAL,
                recorded_at INTEGER NOT NULL,
                accepted INTEGER NOT NULL,
                reject_reason TEXT
            )
            """.trimIndent(),
        )
        db.execSQL(
            "CREATE UNIQUE INDEX idx_trail_points_trail_sequence " +
                "ON trail_points(trail_id, sequence_number)",
        )
        db.execSQL("CREATE INDEX idx_trails_status ON trails(status)")
        createLandmarksTable(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        // Runs inside a transaction. Each step upgrades one version.
        if (oldVersion < 2) createLandmarksTable(db)
    }

    /** Added in version 2. */
    private fun createLandmarksTable(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE landmarks (
                id TEXT PRIMARY KEY NOT NULL,
                trail_id TEXT NOT NULL REFERENCES trails(id) ON DELETE CASCADE,
                number INTEGER NOT NULL,
                note TEXT,
                latitude REAL NOT NULL,
                longitude REAL NOT NULL,
                accuracy REAL,
                created_at INTEGER NOT NULL
            )
            """.trimIndent(),
        )
        db.execSQL(
            "CREATE UNIQUE INDEX idx_landmarks_trail_number ON landmarks(trail_id, number)",
        )
    }

    fun createTrail(id: String, name: String, now: Long) {
        val values = ContentValues().apply {
            put("id", id)
            put("name", name)
            put("status", STATUS_RECORDING)
            put("started_at", now)
            put("distance_meters", 0.0)
            put("created_at", now)
        }
        writableDatabase.insertOrThrow("trails", null, values)
    }

    /** Deletes the trail; its points and landmarks go with it (ON DELETE CASCADE). */
    fun deleteTrail(id: String) {
        writableDatabase.delete("trails", "id = ?", arrayOf(id))
    }

    /** Ended trails, newest first. */
    fun completedTrailIds(): List<String> =
        readableDatabase.query(
            "trails", arrayOf("id"), "status = ?", arrayOf(STATUS_COMPLETED),
            null, null, "started_at DESC",
        ).use { cursor ->
            val ids = ArrayList<String>(cursor.count)
            while (cursor.moveToNext()) ids.add(cursor.getString(0))
            ids
        }

    fun landmarkCount(trailId: String): Int =
        readableDatabase.rawQuery(
            "SELECT COUNT(*) FROM landmarks WHERE trail_id = ?",
            arrayOf(trailId),
        ).use { cursor -> if (cursor.moveToFirst()) cursor.getInt(0) else 0 }

    fun getTrail(id: String): TrailRow? =
        readableDatabase.query(
            "trails", TRAIL_COLUMNS, "id = ?", arrayOf(id), null, null, null,
        ).use { cursor -> if (cursor.moveToFirst()) cursor.toTrail() else null }

    /** The trail that is recording or paused, if any. At most one exists. */
    fun findActiveTrail(): TrailRow? =
        readableDatabase.query(
            "trails",
            TRAIL_COLUMNS,
            "status IN (?, ?)",
            arrayOf(STATUS_RECORDING, STATUS_PAUSED),
            null,
            null,
            "started_at DESC",
            "1",
        ).use { cursor -> if (cursor.moveToFirst()) cursor.toTrail() else null }

    fun setStatus(id: String, status: String) {
        val values = ContentValues().apply { put("status", status) }
        writableDatabase.update("trails", values, "id = ?", arrayOf(id))
    }

    fun completeTrail(id: String, endedAt: Long) {
        val values = ContentValues().apply {
            put("status", STATUS_COMPLETED)
            put("ended_at", endedAt)
        }
        writableDatabase.update("trails", values, "id = ?", arrayOf(id))
    }

    /**
     * Marks the moment the user asked to go back. Points recorded up to this
     * sequence number form the outbound route that is navigated in reverse.
     * Does nothing if a return is already in progress.
     */
    fun beginReturn(id: String, now: Long) {
        writableDatabase.execSQL(
            """
            UPDATE trails
            SET return_started_at = ?,
                return_from_sequence = (
                    SELECT COALESCE(MAX(sequence_number), 0)
                    FROM trail_points WHERE trail_id = ?
                )
            WHERE id = ? AND return_started_at IS NULL
            """.trimIndent(),
            arrayOf<Any>(now, id, id),
        )
    }

    fun cancelReturn(id: String) {
        val values = ContentValues().apply {
            putNull("return_started_at")
            putNull("return_from_sequence")
        }
        writableDatabase.update("trails", values, "id = ?", arrayOf(id))
    }

    fun lastSequence(trailId: String): Int =
        readableDatabase.rawQuery(
            "SELECT COALESCE(MAX(sequence_number), 0) FROM trail_points WHERE trail_id = ?",
            arrayOf(trailId),
        ).use { cursor -> if (cursor.moveToFirst()) cursor.getInt(0) else 0 }

    fun lastAcceptedPoint(trailId: String): PointRow? =
        readableDatabase.query(
            "trail_points",
            POINT_COLUMNS,
            "trail_id = ? AND accepted = 1",
            arrayOf(trailId),
            null,
            null,
            "sequence_number DESC",
            "1",
        ).use { cursor -> if (cursor.moveToFirst()) cursor.toPoint() else null }

    /**
     * Stores a fix. For accepted fixes the trail's distance grows by
     * [distanceMeters], and the first accepted fix becomes the starting point.
     *
     * @return the trail's total distance after the insert.
     */
    fun insertPoint(point: PointRow, distanceMeters: Double): Double =
        writableDatabase.transaction {
            val values = ContentValues().apply {
                put("id", point.id)
                put("trail_id", point.trailId)
                put("sequence_number", point.sequence)
                put("latitude", point.latitude)
                put("longitude", point.longitude)
                putNullable("accuracy", point.accuracy)
                putNullable("speed", point.speed)
                putNullable("bearing", point.bearing)
                put("recorded_at", point.recordedAt)
                put("accepted", if (point.accepted) 1 else 0)
                put("reject_reason", point.rejectReason)
            }
            insertOrThrow("trail_points", null, values)
            if (point.accepted) {
                execSQL(
                    "UPDATE trails SET distance_meters = distance_meters + ? WHERE id = ?",
                    arrayOf<Any>(distanceMeters, point.trailId),
                )
                execSQL(
                    "UPDATE trails SET start_latitude = ?, start_longitude = ? " +
                        "WHERE id = ? AND start_latitude IS NULL",
                    arrayOf<Any>(point.latitude, point.longitude, point.trailId),
                )
            }
            rawQuery(
                "SELECT distance_meters FROM trails WHERE id = ?",
                arrayOf(point.trailId),
            ).use { cursor -> if (cursor.moveToFirst()) cursor.getDouble(0) else 0.0 }
        }

    fun getPoints(trailId: String, acceptedOnly: Boolean): List<PointRow> {
        val selection = if (acceptedOnly) "trail_id = ? AND accepted = 1" else "trail_id = ?"
        return readableDatabase.query(
            "trail_points", POINT_COLUMNS, selection, arrayOf(trailId),
            null, null, "sequence_number ASC",
        ).use { cursor ->
            val points = ArrayList<PointRow>(cursor.count)
            while (cursor.moveToNext()) points.add(cursor.toPoint())
            points
        }
    }

    /** Stores a landmark, numbering it after the trail's highest one. */
    fun addLandmark(
        id: String,
        trailId: String,
        note: String?,
        latitude: Double,
        longitude: Double,
        accuracy: Double?,
        now: Long,
    ): LandmarkRow = writableDatabase.transaction {
        val number = rawQuery(
            "SELECT COALESCE(MAX(number), 0) + 1 FROM landmarks WHERE trail_id = ?",
            arrayOf(trailId),
        ).use { cursor -> if (cursor.moveToFirst()) cursor.getInt(0) else 1 }
        val row = LandmarkRow(id, trailId, number, note, latitude, longitude, accuracy, now)
        val values = ContentValues().apply {
            put("id", row.id)
            put("trail_id", row.trailId)
            put("number", row.number)
            put("note", row.note)
            put("latitude", row.latitude)
            put("longitude", row.longitude)
            putNullable("accuracy", row.accuracy)
            put("created_at", row.createdAt)
        }
        insertOrThrow("landmarks", null, values)
        row
    }

    /** @return whether a landmark was deleted. */
    fun deleteLandmark(trailId: String, id: String): Boolean =
        writableDatabase.delete("landmarks", "id = ? AND trail_id = ?", arrayOf(id, trailId)) > 0

    fun getLandmarks(trailId: String): List<LandmarkRow> =
        readableDatabase.query(
            "landmarks", LANDMARK_COLUMNS, "trail_id = ?", arrayOf(trailId),
            null, null, "number ASC",
        ).use { cursor ->
            val landmarks = ArrayList<LandmarkRow>(cursor.count)
            while (cursor.moveToNext()) landmarks.add(cursor.toLandmark())
            landmarks
        }

    /** A trail plus point counts, in the shape the Flutter side expects. */
    fun trailSnapshot(id: String): Map<String, Any?>? {
        val trail = getTrail(id) ?: return null
        var accepted = 0
        var rejected = 0
        var lastSequence = 0
        readableDatabase.rawQuery(
            """
            SELECT COALESCE(SUM(accepted), 0),
                   COALESCE(SUM(1 - accepted), 0),
                   COALESCE(MAX(sequence_number), 0)
            FROM trail_points WHERE trail_id = ?
            """.trimIndent(),
            arrayOf(id),
        ).use { cursor ->
            if (cursor.moveToFirst()) {
                accepted = cursor.getInt(0)
                rejected = cursor.getInt(1)
                lastSequence = cursor.getInt(2)
            }
        }
        return mapOf(
            "id" to trail.id,
            "name" to trail.name,
            "status" to trail.status,
            "startedAt" to trail.startedAt,
            "endedAt" to trail.endedAt,
            "startLatitude" to trail.startLatitude,
            "startLongitude" to trail.startLongitude,
            "distanceMeters" to trail.distanceMeters,
            "returnStartedAt" to trail.returnStartedAt,
            "returnFromSequence" to trail.returnFromSequence,
            "acceptedPointCount" to accepted,
            "rejectedPointCount" to rejected,
            "lastSequence" to lastSequence,
        )
    }

    private fun Cursor.toTrail() = TrailRow(
        id = getString(0),
        name = getString(1),
        status = getString(2),
        startedAt = getLong(3),
        endedAt = longOrNull(4),
        startLatitude = doubleOrNull(5),
        startLongitude = doubleOrNull(6),
        distanceMeters = getDouble(7),
        returnStartedAt = longOrNull(8),
        returnFromSequence = if (isNull(9)) null else getInt(9),
    )

    private fun Cursor.toPoint() = PointRow(
        id = getString(0),
        trailId = getString(1),
        sequence = getInt(2),
        latitude = getDouble(3),
        longitude = getDouble(4),
        accuracy = doubleOrNull(5),
        speed = doubleOrNull(6),
        bearing = doubleOrNull(7),
        recordedAt = getLong(8),
        accepted = getInt(9) == 1,
        rejectReason = if (isNull(10)) null else getString(10),
    )

    private fun Cursor.toLandmark() = LandmarkRow(
        id = getString(0),
        trailId = getString(1),
        number = getInt(2),
        note = if (isNull(3)) null else getString(3),
        latitude = getDouble(4),
        longitude = getDouble(5),
        accuracy = doubleOrNull(6),
        createdAt = getLong(7),
    )

    private fun Cursor.longOrNull(index: Int): Long? = if (isNull(index)) null else getLong(index)

    private fun Cursor.doubleOrNull(index: Int): Double? = if (isNull(index)) null else getDouble(index)

    private fun ContentValues.putNullable(key: String, value: Double?) {
        if (value == null) putNull(key) else put(key, value)
    }

    companion object {
        const val DATABASE_NAME = "retrace.db"
        const val DATABASE_VERSION = 2

        const val STATUS_RECORDING = "recording"
        const val STATUS_PAUSED = "paused"
        const val STATUS_COMPLETED = "completed"

        // Column order is relied on by toTrail() / toPoint() / toLandmark().
        private val TRAIL_COLUMNS = arrayOf(
            "id", "name", "status", "started_at", "ended_at", "start_latitude",
            "start_longitude", "distance_meters", "return_started_at", "return_from_sequence",
        )
        private val POINT_COLUMNS = arrayOf(
            "id", "trail_id", "sequence_number", "latitude", "longitude", "accuracy",
            "speed", "bearing", "recorded_at", "accepted", "reject_reason",
        )
        private val LANDMARK_COLUMNS = arrayOf(
            "id", "trail_id", "number", "note", "latitude", "longitude", "accuracy", "created_at",
        )

        @Volatile
        private var instance: TrailDatabase? = null

        fun get(context: Context): TrailDatabase =
            instance ?: synchronized(this) {
                instance ?: TrailDatabase(context.applicationContext).also { instance = it }
            }
    }
}
