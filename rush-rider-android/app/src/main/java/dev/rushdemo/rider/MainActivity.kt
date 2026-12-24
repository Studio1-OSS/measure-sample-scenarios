package dev.rushdemo.rider

import android.Manifest
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.automirrored.filled.DirectionsBike
import androidx.compose.material.icons.filled.Payments
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.work.WorkInfo
import androidx.work.WorkManager
import dev.rushdemo.rider.proof.ProofUploadWorker
import dev.rushdemo.rider.ui.EarningsScreen
import dev.rushdemo.rider.ui.UploadStatus
import kotlinx.coroutines.flow.map
import dev.rushdemo.rider.ui.ProfileScreen
import dev.rushdemo.rider.ui.ProofScreen
import dev.rushdemo.rider.ui.RiderTheme
import dev.rushdemo.rider.ui.RiderViewModel
import dev.rushdemo.rider.ui.ShiftScreen
import java.io.File
import sh.measure.android.Measure
import sh.measure.android.attributes.StringAttr
import sh.measure.android.bugreport.MsrShakeListener

class MainActivity : ComponentActivity() {
    private val vm: RiderViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Shake anywhere to report a problem.
        Measure.setShakeListener(object : MsrShakeListener {
            override fun onShake() = reportProblem()
        })
        setContent { RiderTheme { RiderNav(vm) } }
    }

    fun reportProblem() {
        val attributes = mutableMapOf<String, sh.measure.android.attributes.AttributeValue>()
        vm.state.value.order?.let { attributes["order_id"] = StringAttr(it.id) }
        Measure.launchBugReportActivity(takeScreenshot = true, attributes = attributes)
    }
}

private val tabs = listOf(
    Triple("shift", "Shift", Icons.AutoMirrored.Filled.DirectionsBike),
    Triple("earnings", "Earnings", Icons.Filled.Payments),
    Triple("profile", "Profile", Icons.Filled.AccountCircle),
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RiderNav(vm: RiderViewModel) {
    val state by vm.state.collectAsStateWithLifecycle()
    // Measure's Gradle plugin records each destination as a screen view.
    val nav = rememberNavController()
    val route = nav.currentBackStackEntryAsState().value?.destination?.route ?: "shift"
    val snackbar = remember { SnackbarHostState() }
    val activity = LocalActivity.current as MainActivity
    // Saved, because Android may kill the app while the camera is open.
    var photoPath by rememberSaveable { mutableStateOf<String?>(null) }

    val permissions = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { granted ->
        if (granted[Manifest.permission.ACCESS_FINE_LOCATION] == true) vm.setOnline(true) else vm.preciseLocationNeeded()
    }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { saved ->
        val file = photoPath?.let(::File)
        if (saved && file != null && file.length() > 0) vm.onPhotoTaken(file)
    }

    LaunchedEffect(state.message) {
        state.message?.let { snackbar.showSnackbar(it); vm.dismissMessage() }
    }

    Scaffold(
        topBar = {
            TopAppBar(title = { Text(if (route == "proof") "Proof of delivery" else tabs.firstOrNull { it.first == route }?.second ?: "Rush Rider") })
        },
        bottomBar = {
            if (route != "proof") NavigationBar {
                tabs.forEach { (r, label, icon) ->
                    NavigationBarItem(
                        selected = route == r,
                        onClick = { nav.navigate(r) { popUpTo("shift"); launchSingleTop = true } },
                        icon = { Icon(icon, null) },
                        label = { Text(label) },
                    )
                }
            }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        NavHost(nav, startDestination = "shift", modifier = androidx.compose.ui.Modifier.padding(padding)) {
            composable("shift") {
                ShiftScreen(
                    state = state,
                    onToggleOnline = { online ->
                        if (!online) vm.setOnline(false) else permissions.launch(buildList {
                            // Android ignores a request for precise location alone.
                            add(Manifest.permission.ACCESS_FINE_LOCATION)
                            add(Manifest.permission.ACCESS_COARSE_LOCATION)
                            if (Build.VERSION.SDK_INT >= 33) add(Manifest.permission.POST_NOTIFICATIONS)
                        }.toTypedArray())
                    },
                    onAccept = vm::accept,
                    onAdvance = vm::advance,
                    onProof = { nav.navigate("proof") },
                )
            }
            composable("proof") {
                LaunchedEffect(state.order) { if (state.order == null) nav.popBackStack("shift", false) }
                val orderId = state.order?.id
                val upload by remember(orderId) {
                    WorkManager.getInstance(activity).getWorkInfosForUniqueWorkFlow(ProofUploadWorker.workName(orderId ?: "none"))
                        .map { infos -> infos.lastOrNull()?.toUploadStatus() }
                }.collectAsStateWithLifecycle(initialValue = null)
                ProofScreen(
                    state = state,
                    upload = upload,
                    showSamplePhoto = BuildConfig.DEBUG,
                    onTakePhoto = {
                        val order = state.order ?: return@ProofScreen
                        val file = File(activity.cacheDir, "proof-${order.id}.jpg").also { photoPath = it.path }
                        camera.launch(FileProvider.getUriForFile(activity, "${activity.packageName}.files", file))
                    },
                    onSamplePhoto = vm::useSamplePhoto,
                    onDelivered = { uploaded -> vm.markDelivered(uploaded) },
                )
            }
            composable("earnings") {
                LaunchedEffect(Unit) { vm.refresh() }
                EarningsScreen(state.earnings)
            }
            composable("profile") {
                var weak by remember { mutableStateOf(vm.simulateWeakSignal) }
                ProfileScreen(
                    rider = state.rider,
                    version = "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                    server = BuildConfig.RIDER_API,
                    debug = BuildConfig.DEBUG,
                    weakSignal = weak,
                    onWeakSignal = { weak = it; vm.setSimulateWeakSignal(it) },
                    onReportProblem = activity::reportProblem,
                )
            }
        }
    }
}

private fun WorkInfo.toUploadStatus() = UploadStatus(
    state = when (state) {
        WorkInfo.State.SUCCEEDED -> "succeeded"
        WorkInfo.State.RUNNING -> "running"
        WorkInfo.State.FAILED, WorkInfo.State.CANCELLED -> "failed"
        else -> "waiting"
    },
    sent = progress.getLong(ProofUploadWorker.SENT, 0),
    total = progress.getLong(ProofUploadWorker.TOTAL, 0),
    attempt = runAttemptCount,
)
