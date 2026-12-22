/*
O* This is an implementation of the CEPB, corCEPB, CEPN algorithms.
*
* This file is part of the SPMF DATA MINING SOFTWARE * (http://www.philippe-fournier-viger.com/spmf).
*
* SPMF is free software: you can redistribute it and/or modify it under the * terms of the GNU General Public License as published by the Free Software * Foundation, either version 3 of the License, or (at your option) any later * version. *

* SPMF is distributed in the hope that it will be useful, but WITHOUT ANY * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR * A PARTICULAR PURPOSE. See the GNU General Public License for more details. *
*
* You should have received a copy of the GNU General Public License along with * SPMF. If not, seeÂ .
*
* Do not remove copyright and license information.
*
*  Copyright (c) 2019 Jiaxuan Li
*/
package parallel;

import ca.pfv.spmf.algorithms.sequentialpatterns.cost.*;
import java.io.BufferedWriter;
import java.io.FileWriter;
import java.io.IOException;
import java.text.DecimalFormat;
import java.math.BigDecimal;
import java.util.*;
import java.util.Map.Entry;
import java.util.concurrent.*;

/**
 * CEPB song song, ban chia nho nhanh nang (work stealing).
 * Moi su kien goc van la mot viec nhu AlgoCEPBParallel. Khac o cho: khi hang doi cua luong
 * sap can, luong tach nhanh con dang duyet thanh viec moi de luong ranh lay lam.
 * Quy tac tim mau, cat tia va luu mau giong het ban goc.
 */
public final class AlgoCEPBStealing {
	private static final int maximumPatternLength = 999;
	/** So viec cho toi thieu ma moi luong giu san cho luong khac lay. */
	private static final int SURPLUS = 3;
	private final int minimumSupport;
	private final double maximumCost;
	private final double minimumOccpuancy;
	private final boolean useLowerBound;
	private SequenceDatabase sequenceDatabase;
	private int patternCount;
	private int consideredPatternCount;
	private int projectedDatabaseCount;
	private long taskCount;
	private double peakMemory;
	private long elapsedMillis;
	private long phase1Nanos;
	private long phase2Nanos;
	private long phase3Nanos;

	public AlgoCEPBStealing(int minimumSupport, double maximumCost,
			double minimumOccupancy, boolean useLowerBound) {
		this.minimumSupport = minimumSupport;
		this.maximumCost = maximumCost;
		this.minimumOccpuancy = minimumOccupancy;
		this.useLowerBound = useLowerBound;
	}

	public synchronized void run(String input, String output, int threads)
			throws IOException, InterruptedException, ExecutionException {
		if (threads < 1) {
			throw new IllegalArgumentException("threads must be positive");
		}
		// The SPMF loader assigns IDs through a process-wide DataMapper.
		synchronized (DataMapper.class) {
			runWithMapper(input, output, threads);
		}
	}

	private void runWithMapper(String input, String output, int threads)
			throws IOException, InterruptedException, ExecutionException {
		long start = System.nanoTime();
		patternCount = consideredPatternCount = projectedDatabaseCount = 0;
		taskCount = 0;
		peakMemory = 0;
		sequenceDatabase = new SequenceDatabase();
		sequenceDatabase.loadFile(input);
		Map<Integer, Map<Integer, Pair>> roots = findSequencesContainingItems();
		compactSequences(roots);
		List<Entry<Integer, Map<Integer, Pair>>> work = new ArrayList<>();
		for (Entry<Integer, Map<Integer, Pair>> root : roots.entrySet()) {
			if (root.getValue().size() >= minimumSupport) {
				work.add(root);
			} else {
				// The original counts even rejected roots as candidates.
				consideredPatternCount++;
			}
		}
		work.sort(Comparator.comparingInt(
				(Entry<Integer, Map<Integer, Pair>> root) -> root.getValue().size()).reversed());

		sampleMemory();
		long phase2Start = System.nanoTime();
		List<Store> completed = runBranches(work, threads);
		long phase3Start = System.nanoTime();

		SequentialPatterns patterns = new SequentialPatterns("CEPB parallel");
		for (Store branch : completed) {
			patternCount += branch.patternCount;
			consideredPatternCount += branch.consideredPatternCount;
			projectedDatabaseCount += branch.projectedDatabaseCount;
			taskCount += branch.taskCount;
			for (int level = 1; level < branch.patterns.levels.size(); level++) {
				for (SequentialPattern pattern : branch.patterns.levels.get(level)) {
					patterns.addSequence(pattern, level);
				}
			}
		}
		if (output != null) {
			writeResults(output, patterns);
		}
		sampleMemory();
		long end = System.nanoTime();
		phase1Nanos = phase2Start - start;
		phase2Nanos = phase3Start - phase2Start;
		phase3Nanos = end - phase3Start;
		elapsedMillis = TimeUnit.NANOSECONDS.toMillis(end - start);
	}

	private List<Store> runBranches(List<Entry<Integer, Map<Integer, Pair>>> work, int threads)
			throws InterruptedException, ExecutionException {
		ForkJoinPool pool = new ForkJoinPool(threads);
		// Moi luong co mot kho rieng, ke ca luong phu ma ForkJoinPool co the tao them.
		Queue<Store> allStores = new ConcurrentLinkedQueue<>();
		ThreadLocal<Store> stores = ThreadLocal.withInitial(() -> {
			Store store = new Store();
			allStores.add(store);
			return store;
		});
		try {
			// Viec goc: dua moi nhanh vao hang doi; chi hoan tat khi moi viec con da xong.
			ForkJoinTask<?> all = pool.submit(new CountedCompleter<Void>() {
				private static final long serialVersionUID = 1L;

				@Override
				public void compute() {
					setPendingCount(work.size());
					for (Entry<Integer, Map<Integer, Pair>> root : work) {
						new BranchTask(this, stores, root).fork();
					}
					tryComplete();
				}
			});
			while (true) {
				try {
					all.get(20, TimeUnit.MILLISECONDS);
					break;
				} catch (TimeoutException stillRunning) {
					sampleMemory();
				}
			}
		} finally {
			pool.shutdownNow();
			// Cho moi luong dung han roi moi tra bang DataMapper dung chung.
			boolean interrupted = false;
			while (!pool.isTerminated()) {
				try {
					pool.awaitTermination(1, TimeUnit.SECONDS);
				} catch (InterruptedException exception) {
					interrupted = true;
				}
			}
			if (interrupted) {
				Thread.currentThread().interrupt();
			}
		}
		return new ArrayList<>(allStores);
	}

	/** Ket qua va bo dem rieng cua mot luong; chi luong do ghi vao. */
	private static final class Store {
		private final SequentialPatterns patterns = new SequentialPatterns("CEPB thread");
		private int patternCount;
		private int consideredPatternCount;
		private int projectedDatabaseCount;
		private long taskCount;
	}

	private void sampleMemory() {
		Runtime runtime = Runtime.getRuntime();
		peakMemory = Math.max(peakMemory,
				(runtime.totalMemory() - runtime.freeMemory()) / 1048576.0);
	}

	public void printStatistics() {
		System.out.println("Pattern count : " + patternCount);
		System.out.println("Total time : " + elapsedMillis + " ms"
				+ " | phase1_ms: " + BigDecimal.valueOf(phase1Nanos, 6).toPlainString()
				+ " | phase2_ms: " + BigDecimal.valueOf(phase2Nanos, 6).toPlainString()
				+ " | phase3_ms: " + BigDecimal.valueOf(phase3Nanos, 6).toPlainString());
		System.out.println("Max memory (mb) : " + peakMemory);
		System.out.println("Candidates: " + consideredPatternCount);
		System.out.println("Projections: " + projectedDatabaseCount);
		System.out.println("Tasks: " + taskCount);
	}

	private void writeResults(String output, SequentialPatterns patterns) throws IOException {
		try (BufferedWriter writer = new BufferedWriter(new FileWriter(output))) {
			writer.write("@FILETYPE=\"Cost-efficient Sequential patterns\"");
			writer.newLine();
			writer.write("@SOURCE=\"SPMF SOFTWARE https://philippe-fournier-viger.com/spmf/\"");
			writer.newLine();
			DecimalFormat df = new DecimalFormat("0.000");
			// For each level
			for (List<SequentialPattern> level : patterns.levels) {
				// For each pattern
				for (SequentialPattern pattern : level) {
					// Write the pattern
					writer.write(pattern.eventSetstoString());
					writer.write(" #SUP: " + pattern.getAbsoluteSupport());
					writer.write(" #AVGCOST: " + df.format(pattern.getAverageCost()));
					writer.write(" #OCCUP: " + df.format(pattern.getOccupancy()));
					writer.newLine();
				}
			}
		}
	}

	private Map<Integer, Map<Integer, Pair>> findSequencesContainingItems() {

		Map<Integer, Map<Integer, Pair>> mapSequenceID = new HashMap<Integer, Map<Integer, Pair>>();

		for (int i = 0; i < sequenceDatabase.size(); i++) {
			Event[] sequence = sequenceDatabase.getSequences().get(i);

			for (Event token : sequence) {
				if (token.getId() >= 0) {
					if (mapSequenceID.get(token.getId()) == null) {
						Map<Integer, Pair> seqIdCost = new HashMap<>();
						seqIdCost.put(i, new Pair(token.getCost(), sequence.length, i + 1));
						mapSequenceID.put(token.getId(), seqIdCost);
					} else {
						if (!mapSequenceID.get(token.getId()).keySet().contains(i))
							mapSequenceID.get(token.getId()).put(i, new Pair(token.getCost(), sequence.length, i + 1));
					}
				}
			}

		}

		return mapSequenceID;
	}

	private void compactSequences(Map<Integer, Map<Integer, Pair>> mapSequenceID) {
		for (int i = 0; i < sequenceDatabase.size(); i++) {
			Event[] sequence = sequenceDatabase.getSequences().get(i);
			int currentPosition = 0;
			for (Event token : sequence) {
				if (token.getId() >= 0) {
					boolean isFrequent = mapSequenceID.get(token.getId()).size() >= minimumSupport;
					if (isFrequent) {
						sequence[currentPosition] = token;
						currentPosition++;
					}
				} else if (token.getId() == -2) {
					if (currentPosition > 0) {
						sequence[currentPosition] = new Event(-2, -99);
					}
					Event[] newSequence = new Event[currentPosition + 1];
					System.arraycopy(sequence, 0, newSequence, 0, currentPosition + 1);
					sequenceDatabase.getSequences().set(i, newSequence);
				}

			}

		}
	}

	/** Mot viec: hoac ca mot nhanh goc, hoac mot nhanh con duoc tach ra giua chung. */
	private final class BranchTask extends CountedCompleter<Void> {
		private static final long serialVersionUID = 1L;
		private final transient ThreadLocal<Store> stores;
		private transient Map.Entry<Integer, Map<Integer, Pair>> entry;
		private transient List<PseudoSequence> database;
		private final int k;
		private final int lastPosition;
		private transient int[] patternBuffer;
		private transient Store store;
		private transient ArrayList<CostUtilityPair> costUtilityPairs;

		/** Viec la ca mot nhanh goc. */
		BranchTask(CountedCompleter<?> parent, ThreadLocal<Store> stores,
				Map.Entry<Integer, Map<Integer, Pair>> entry) {
			super(parent);
			this.stores = stores;
			this.entry = entry;
			this.k = 1;
			this.lastPosition = 0;
		}

		/** Viec la mot nhanh con: chep tien to hien tai de khong dung chung bo dem voi viec cha. */
		BranchTask(CountedCompleter<?> parent, ThreadLocal<Store> stores, List<PseudoSequence> database,
				int k, int lastPosition, int[] prefix) {
			super(parent);
			this.stores = stores;
			this.database = database;
			this.k = k;
			this.lastPosition = lastPosition;
			this.patternBuffer = Arrays.copyOf(prefix, lastPosition + 1);
		}

		@Override
		public void compute() {
			store = stores.get();
			store.taskCount++;
			if (entry != null) {
				patternBuffer = new int[2000];
				mineRoot();
				entry = null;
			} else {
				patternBuffer = Arrays.copyOf(patternBuffer, 2000);
				List<PseudoSequence> projected = database;
				database = null;
				recursionSingleEvents(projected, k, lastPosition);
			}
			patternBuffer = null;
			tryComplete();
		}

		private void mineRoot() {
			store.consideredPatternCount++;
			int support = entry.getValue().size();
			List<Integer> sequenceID = new ArrayList<Integer>(entry.getValue().keySet());

			if (support >= minimumSupport) {
				// calculate lower_bound
				int event = entry.getKey();
				double averageCost = getAverageCostWithSingleEvent(entry.getValue());
				double occupancy = getOccupancyWithSingleEvent(entry.getValue());
				if (averageCost <= maximumCost && occupancy >= minimumOccpuancy) {
					this.costUtilityPairs = getListOfCostUtility(entry.getValue());
					// save pattern which has one event
					savePattern(event, averageCost, occupancy, entry.getValue(), costUtilityPairs);
				}
				double lowerSupportCost = getLowerBound(minimumSupport, entry.getValue());
				// AMSC lowerbound
				double lowerBoundOfCost = lowerSupportCost / minimumSupport;

				double upperBoundOfOccupancy = getUpperBoundOccupancyWithSingleEvnet(entry.getValue());
				if ((lowerBoundOfCost <= maximumCost && upperBoundOfOccupancy >= minimumOccpuancy)
						|| (useLowerBound == false)) {
					// Create the prefix for this projected database by copying the item in the
					// buffer
					patternBuffer[0] = event;
					if (maximumPatternLength > 1) {
						// build the projected database for that item
						List<PseudoSequence> projectedDatabase = buildProjectedDatabaseSingleItems(event,
								sequenceID);
						store.projectedDatabaseCount++;
						recursionSingleEvents(projectedDatabase, 2, 0);
					}
				}
			}
		}

		private ArrayList<CostUtilityPair> getListOfCostUtility(Map<Integer, Pair> seqIdPair) {
			ArrayList<CostUtilityPair> newCostUtilityPairs = new ArrayList<>();
			for (Entry<Integer, Pair> entry : seqIdPair.entrySet()) {
				newCostUtilityPairs
						.add(new CostUtilityPair(entry.getValue().getCost(), sequenceDatabase.getSequenceUtility(entry.getKey())));
			}
			return newCostUtilityPairs;

		}
		private void savePattern(int event, Double averageCost, double occupancy, Map<Integer, Pair> sequcenIdCost,
				ArrayList<CostUtilityPair> costUtilityPairs) {
			store.patternCount++;
			SequentialPattern pattern = new SequentialPattern();
			pattern.addEventset(new EventSet(event));
			// get event's located sequence id
			ArrayList<Integer> sequenceIDS = new ArrayList<Integer>(sequcenIdCost.keySet());
			pattern.setCostUtilityPairs(costUtilityPairs);
			pattern.setAverageCost(averageCost);
			pattern.setSequencesIDs(sequenceIDS);
			pattern.setOccupancy(occupancy);
			store.patterns.addSequence(pattern, 1);

		}
		private double getAverageCostWithSingleEvent(Map<Integer, Pair> sequenceIdCost) {
			double costOfPattern = 0;
			for (Entry<Integer, Pair> token : sequenceIdCost.entrySet()) {
				costOfPattern += token.getValue().getCost();
			}
			return costOfPattern / sequenceIdCost.size();
		}

		private double getLowerBound(int minimumSupport, Map<Integer, Pair> sequenceIdCost) {
			List<Double> eventCostInEachSequence = new ArrayList<Double>();
			Collection<Pair> pairs = sequenceIdCost.values();
			for (Pair token : pairs) {
				eventCostInEachSequence.add(token.getCost());
			}
			Collections.sort(eventCostInEachSequence);
			double lowerBound = 0;
			for (int i = 0; i < minimumSupport; i++) {
				lowerBound += eventCostInEachSequence.get(i);
			}

			return lowerBound;
		}
		private double getOccupancyWithSingleEvent(Map<Integer, Pair> sequenceIDLength) {
			double occupancy = 0.0;
			for (Map.Entry<Integer, Pair> entry : sequenceIDLength.entrySet()) {
				// because of end symbol -2
				int lenthOfSeq = entry.getValue().getTotalLengthOfSeq() - 1;
				occupancy += (1.0 / lenthOfSeq);
			}
			return occupancy / sequenceIDLength.size();
		}

		/**
		 * This method calculates the occupancy of the pattern containing more than two
		 * events
		 * 
		 * @param pseudoSequenceList list of pseudo sequences
		 * @param patternLength      the pattern's length
		 * 
		 * @return the pattern's occupancy
		 */
		private double getOccupancyWithMultipleEvents(List<PseudoSequence> pseudoSequenceList, float patternLength) {
			double occupancy = 0.0;
			for (PseudoSequence token : pseudoSequenceList) {
				int lengthOfSeq = token.getSequenceLength() - 1;
				occupancy += patternLength / lengthOfSeq;
			}
			return occupancy / pseudoSequenceList.size();
		}

		private double getUpperBoundOccupancyWithSingleEvnet(Map<Integer, Pair> sequenceIDLength) {
			double upperOccupancy = 0;
			ArrayList<Double> upperOccupList = new ArrayList<>();
			for (Map.Entry<Integer, Pair> entry : sequenceIDLength.entrySet()) {
				int lenOfSeq = entry.getValue().getTotalLengthOfSeq() - 1;
				upperOccupList.add((1.0 + (lenOfSeq - entry.getValue().getIndexOfNextEvent())) / lenOfSeq);
			}
			Collections.sort(upperOccupList, new Comparator<Double>() {
				public int compare(Double a, Double b) {
					return b.compareTo(a);
				}
			});
			for (int i = 0; i < minimumSupport; i++) {
				upperOccupancy += upperOccupList.get(i);
			}
			return upperOccupancy / minimumSupport;
		}
		private List<PseudoSequence> buildProjectedDatabaseSingleItems(int event, List<Integer> sequenceIDs) {
			List<PseudoSequence> projectedDatabase = new ArrayList<PseudoSequence>();

			// for each sequence that contains the current item
			loopSeq: for (int sequenceID : sequenceIDs) {
				Event[] sequence = sequenceDatabase.getSequences().get(sequenceID);

				// for each token in this sequence (item or end of sequence (-2)
				// find item by niki
				for (int j = 0; sequence[j].getId() != -2; j++) {
					int token = sequence[j].getId();

					// if it is the item that we want to use for projection
					if (token == event) {
						// if it is not the end of the sequence
						if (sequence[j + 1].getId() != -2) {
							PseudoSequence pseudoSequence = new PseudoSequence(sequenceID, j + 1, sequence.length);
							projectedDatabase.add(pseudoSequence);
						}

						// break because we have found what we have created the pseudosequence for the
						// current sequence
						continue loopSeq;
					}
				}
			}
			return projectedDatabase; // return the projected database
		}
		private void recursionSingleEvents(List<PseudoSequence> database, int k, int lastBufferPositionOfPattern) {

			Map<Integer, List<PseudoSequence>> eventsPseudoSequence = findAllFrequentPairsSingleEvents(database);
				for (Map.Entry<Integer, List<PseudoSequence>> entry : eventsPseudoSequence.entrySet()) {
					store.consideredPatternCount++;
					int support = entry.getValue().size();
					if (support >= minimumSupport) {
						patternBuffer[lastBufferPositionOfPattern + 1] = -1;
						patternBuffer[lastBufferPositionOfPattern + 2] = entry.getKey();
						// get lowerBound of patterns which have more than two events
						double lowerSupportCost = getLowerBound(lastBufferPositionOfPattern, entry.getKey(),
								entry.getValue());
						double lowerboundOfCost = lowerSupportCost / minimumSupport;
						double averageCost = getAverageCostWithMulEvents(lastBufferPositionOfPattern, entry.getValue(),
								entry.getKey());
						double occupancy = getOccupancyWithMultipleEvents(entry.getValue(), k);
						double upperBoundOfOccupancy = getOccupancyWithMultipleEvents(entry.getValue(), k);
						if (averageCost <= maximumCost && occupancy >= minimumOccpuancy) {
							this.costUtilityPairs = setListOfCostUtility(lastBufferPositionOfPattern + 2, entry.getValue());
							savePattern(lastBufferPositionOfPattern + 2, entry.getValue(), averageCost, occupancy,
									costUtilityPairs);
						}
						if ((lowerboundOfCost <= maximumCost && upperBoundOfOccupancy >= minimumOccpuancy)
								|| (!useLowerBound)) {
							// make a recursive call
							if (k < maximumPatternLength) {
								store.projectedDatabaseCount++;
								if (getSurplusQueuedTaskCount() < SURPLUS) {
									// Hang doi sap can: tach nhanh con thanh viec moi cho luong ranh.
									BranchTask child = new BranchTask(this, stores, entry.getValue(), k + 1,
											lastBufferPositionOfPattern + 2, patternBuffer);
									addToPendingCount(1);
									child.fork();
								} else {
									recursionSingleEvents(entry.getValue(), k + 1, lastBufferPositionOfPattern + 2);
								}
							}
						}
					}
				}
		}

		private ArrayList<CostUtilityPair> setListOfCostUtility(int lastBufferPosition,
				List<PseudoSequence> pseudoSequences) {

			ArrayList<CostUtilityPair> costUtilityPairs = new ArrayList<>();
			List<Integer> eventsIdBeforeCurrentEvent = new ArrayList<Integer>();
			SequentialPattern pattern = new SequentialPattern();
			EventSet currentEventset = new EventSet();
			// get current pattern
			for (int i = 0; i <= lastBufferPosition; i++) {
				int token = patternBuffer[i];
				if (token >= 0) {
					currentEventset.addEvent(token);
					eventsIdBeforeCurrentEvent.add(token);
				} else if (token == -1) {
					pattern.addEventset(currentEventset);
					currentEventset = new EventSet();
				}
			}
			pattern.addEventset(currentEventset);

			for (PseudoSequence token : pseudoSequences) {
				int currentEventPosition = (token.indexFirstItem) - 1;
				int sequenceId = token.sequenceID;
				double costOfPattern = 0;
				Event[] events = sequenceDatabase.getSequences().get(sequenceId);
				// the pointer of eventsBeforeCurrentEvent
				int j = 0;
				// calculate pattern's cost at the sequences where it appears
				for (int i = 0; i <= currentEventPosition; i++) {
					if (events[i].getId() == eventsIdBeforeCurrentEvent.get(j)) {
						costOfPattern += events[i].getCost();
						j++;
					}
				}
				costUtilityPairs.add(new CostUtilityPair(costOfPattern, sequenceDatabase.getSequenceUtility(sequenceId)));
			}
			return costUtilityPairs;

		}
		private Map<Integer, List<PseudoSequence>> findAllFrequentPairsSingleEvents(List<PseudoSequence> sequences) {
			Map<Integer, List<PseudoSequence>> mapEventsPseudoSequences = new HashMap<Integer, List<PseudoSequence>>();
			for (PseudoSequence pseudoSequence : sequences) {
				int sequenceID = pseudoSequence.getOriginalSequenceID();
				Event[] sequence = sequenceDatabase.getSequences().get(sequenceID);

				// for each token in this sequence
				for (int i = pseudoSequence.indexFirstItem; sequence[i].getId() != -2; i++) {
					int token = sequence[i].getId();

					// if it is an item
					if (token >= 0) {
						// get the pair object stored in the map if there is one already
						List<PseudoSequence> listSequences = mapEventsPseudoSequences.get(token);
						// if there is no pair object yet
						if (listSequences == null) {
							listSequences = new ArrayList<PseudoSequence>();
							// store the pair object that we created
							mapEventsPseudoSequences.put(token, listSequences);
						}

						// Check if that sequence as already been added to the projected database of
						// this item
						boolean ok = true;
						if (listSequences.size() > 0) {
							ok = listSequences.get(listSequences.size() - 1).sequenceID != sequenceID;
						}
						// if not we add it
						if (ok) {
							listSequences.add(new PseudoSequence(sequenceID, i + 1, sequence.length));
						}
					}
				}

			}
			return mapEventsPseudoSequences;
		}
		private double getLowerBound(int lastBufferPosition, int currentEvent, List<PseudoSequence> pseudoSequences) {
			double lowerSupportCost = 0;
			List<Integer> eventsBeforeCurrentEvent = new ArrayList<Integer>();
			// get the eventSet before the current event
			for (int i = 0; i <= lastBufferPosition; i++) {
				int token = patternBuffer[i];
				if (token >= 0) {
					eventsBeforeCurrentEvent.add(token);
				}
			}
			// get the pattern containing all events
			eventsBeforeCurrentEvent.add(currentEvent);
			// calculate pattern's cost
			ArrayList<Double> listOfCost = new ArrayList<Double>();
			for (PseudoSequence token : pseudoSequences) {
				double costOfPattern = 0;
				int currentEventPosition = (token.indexFirstItem) - 1;
				int sequenceId = token.sequenceID;
				Event[] events = sequenceDatabase.getSequences().get(sequenceId);
				// the pointer of eventsBeforeCurrentEvent
				int j = 0;
				for (int i = 0; i <= currentEventPosition; i++) {
					if (events[i].getId() == eventsBeforeCurrentEvent.get(j)) {
						costOfPattern += events[i].getCost();
						j++;
					}
				}
				listOfCost.add(costOfPattern);
			}
			// calculate the sum of the first minimum support number of the pattern's cost
			Collections.sort(listOfCost);
			for (int i = 0; i < minimumSupport; i++) {
				lowerSupportCost += listOfCost.get(i);
			}

			return lowerSupportCost;
		}
		private void savePattern(int lastBufferPosition, List<PseudoSequence> pseudoSequences, double averageCost,
				double occupancy, ArrayList<CostUtilityPair> costUtilityPairs) {
			// increase the number of pattern found for statistics purposes
			store.patternCount++;
			// create a set to record events before currentEvent
			List<Integer> eventsIdBeforeCurrentEvent = new ArrayList<Integer>();

			SequentialPattern pattern = new SequentialPattern();
			int eventsetCount = 0;
			EventSet currentEventset = new EventSet();
			for (int i = 0; i <= lastBufferPosition; i++) {
				int token = patternBuffer[i];
				if (token >= 0) {
					currentEventset.addEvent(token);
					eventsIdBeforeCurrentEvent.add(token);
				} else if (token == -1) {
					pattern.addEventset(currentEventset);
					currentEventset = new EventSet();
					eventsetCount++;
				}
			}
			pattern.addEventset(currentEventset);
			eventsetCount++;

			List<Integer> sequencesIDs = new ArrayList<Integer>(pseudoSequences.size());
			for (int i = 0; i < pseudoSequences.size(); i++) {
				sequencesIDs.add(pseudoSequences.get(i).sequenceID);
			}
			pattern.setCostUtilityPairs(costUtilityPairs);
			// add sequenceIDs
			pattern.setSequencesIDs(sequencesIDs);
			pattern.setAverageCost(averageCost);
			pattern.setOccupancy(occupancy);
			store.patterns.addSequence(pattern, eventsetCount);

		}
		private double getAverageCostWithMulEvents(int lastBufferPosition, List<PseudoSequence> pseudoSequences,
				int currentEvent) {
			List<Integer> eventsIdBeforeCurrentEvent = new ArrayList<Integer>();
			double costOfPattern = 0;
			for (int i = 0; i <= lastBufferPosition; i++) {
				int token = patternBuffer[i];
				if (token >= 0) {
					eventsIdBeforeCurrentEvent.add(token);
				}
			}
			eventsIdBeforeCurrentEvent.add(currentEvent);
			for (PseudoSequence token : pseudoSequences) {
				int currentEventPosition = (token.indexFirstItem) - 1;
				int sequenceId = token.sequenceID;
				Event[] events = sequenceDatabase.getSequences().get(sequenceId);
				// the pointer of eventsBeforeCurrentEvent
				int j = 0;
				for (int i = 0; i <= currentEventPosition; i++) {
					if (events[i].getId() == eventsIdBeforeCurrentEvent.get(j)) {
						costOfPattern += events[i].getCost();
						j++;
					}
				}
			}

			return costOfPattern / pseudoSequences.size();

		}
	}
}
