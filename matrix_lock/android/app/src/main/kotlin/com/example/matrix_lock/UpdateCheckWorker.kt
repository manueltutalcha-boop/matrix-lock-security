package com.example.matrix_lock

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class UpdateCheckWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val config = LockConfigStore.load(applicationContext)
        if (!config.autoUpdateCheckEnabled) {
            return@withContext Result.success()
        }

        val result = UpdateManager.checkForUpdate(applicationContext)
        if (result.error != null) {
            return@withContext if (runAttemptCount < 2) Result.retry() else Result.success()
        }

        if (result.available && result.latestComparableCode > config.lastNotifiedVersionCode) {
            UpdateManager.showUpdateNotification(applicationContext, result)
            LockConfigStore.setLastNotifiedVersionCode(
                applicationContext,
                result.latestComparableCode
            )
        }

        Result.success()
    }
}
