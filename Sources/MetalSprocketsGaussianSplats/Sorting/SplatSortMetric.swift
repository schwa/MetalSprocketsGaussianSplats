/// What the depth sort measures. Chosen at pipeline compile time.
public enum SplatSortMetric: String, CaseIterable, Sendable {
    /// View-space z: distance to the camera plane.
    case viewDepth
    /// Euclidean distance to the camera position. Order does not change when
    /// the camera only rotates.
    case radialDistance
}
