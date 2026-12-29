# Feature Specification: Adaptive Telemetry-Based Objective Spawning

This document details the implementation of a dynamic system that procedurally selects coordinates for both the **Gold Bar** and **Team Hideouts** using player movement data. This system replaces static configurations to ensure the playable map organically expands as players discover new routes.

---

## 1. Trigger Condition & Scope
The system remains dormant unless the following condition is met:
* **Activation:** Triggered only if the total count of hand-picked spawn locations is **less than 15**.
* **Scope:** When active, this algorithm controls the selection of **both** the Gold Bar spawn and the Team Hideout locations.
* **Bootstrapping (Initial Seed):** Hand-picked locations are included as initial valid candidates for both Gold Spawns and Hideouts so the game can start immediately before player telemetry populates the map.

---

## 2. Environment Setup
The "Playable Zone" is defined by the physical limits of the initial hand-picked markers.

### A. The Bounding Box
* **Calculation:** On resource start, determine the $\min(X, Y)$ and $\max(X, Y)$ coordinates from all hand-picked locations.
* **Padding:** Apply a **10% outward buffer** to these dimensions to create the "Active Game Boundary."

### B. The Exploration Grid
* Subdivide the Bounding Box into a 2D grid of **$50\text{m} \times 50\text{m}$ cells**.
* Each cell tracks:
  * `visitCount`: Number of valid telemetry points (or initial hand-picked seeds) recorded in this cell.
  * `spawnCount`: Number of times this cell has hosted an objective (Gold or Hideout).

---

## 3. Telemetry Integration
Periodic location saving is already implemented. The system must leverage the existing `location.reop.lua` (Location Repository) to identify viable vehicular paths.

* **Data Source:** Access `location.reop.lua` to retrieve saved player coordinates within the Bounding Box.
* **Filter (`speedMet`):** Only coordinates where `speedMet == true` are considered valid candidates. This ensures objectives never spawn in areas where players are stuck, wedged, or immobile.
* **Grid Mapping:** Every valid coordinate from the repository (plus the initial hand-picked locations) is assigned to its corresponding $50\text{m} \times 50\text{m}$ grid cell to populate `visitCount`.

---

## 4. The "Path Discovery" Selection Algorithm
When a new round begins, the system selects coordinates for both the **Gold Spawn** and the **Hideout** using a weighted random selection across all cells where `visitCount > 0`.

### A. The Weight Formula ($W$)
For every candidate cell, calculate its weight:

$$W = \frac{D \times (1 + E \times \beta)}{S + 1}$$

| Variable | Description |
| :--- | :--- |
| **$D$ (Distance)** | Euclidean distance from the reference point (e.g., previous objective or map center). Encourages longer drives. |
| **$E$ (Exploration)** | **Path Sampling:** Draw a straight line from the reference point to the candidate cell, sampling every $50$ units. $E$ is the count of sampled cells where `visitCount == 0`. |
| **$S$ (Spawn Count)** | The number of times this specific cell has already hosted an objective. Penalizes repetition. |
| **$\beta$ (Bias)** | A tuning multiplier (recommended: $2.0$) to prioritize routes that force players through unvisited sectors. |

### B. Selection Workflow
1. **Pick Gold Spawn:** Run the weighted selection to pick a cell (using the last capture point or map center as the reference point). Pick a random valid coordinate (`speedMet == true` or hand-picked seed) from that cell.
2. **Pick Hideout:** Run the weighted selection a second time, setting the newly chosen **Gold Spawn** as the reference point for both Distance ($D$) and Path Exploration ($E$). This ensures the delivery route is long and encourages players to drive through unvisited cells.

---

## 5. Technical Implementation Notes

### Integration with `location.reop.lua`
The implementation should query the existing repository to:
* Fetch all saved locations within `(minX, minY, maxX, maxY)`.
* Filter for locations where `speedMet == true`.

### Grid Processing & Performance
* Calculate the **Exploration Score ($E$)** using a lightweight line-stepping function (interpolating every $50$ units) rather than complex pathfinding.
* To prevent CPU spikes on large grids, consider shortlisting the top 20 candidate cells by distance/novelty before running the line-sampling calculation.
* Cells with `visitCount == 0` are never selected as spawn candidates, but they are counted toward the Path Exploration score ($E$) to incentivize players to drive through them.

---

## 6. Expected Gameplay Loop
1. **Early Game:** Objectives spawn at the hand-picked seed locations. As players drive between them, `location.reop.lua` populates the grid cells along the main roads.
2. **Mid Game:** The algorithm detects unvisited cells between known points and places Gold Spawns and Hideouts to encourage players to cut through new alleyways and off-road routes.
3. **Late Game:** As most reachable cells become visited ($E \to 0$), the algorithm naturally shifts to prioritizing distance ($D$) and novelty ($S$), keeping matches varied across the entire discovered map.