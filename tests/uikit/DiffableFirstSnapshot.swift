// On iOS 15 link with shims/mobile/DataSourceInvalidation.m. A Swift diffable source
// binds twice. The very first layout invalidation is enough to enter a lazy getter twice.
import UIKit

private final class CheckingLayout: UICollectionViewCompositionalLayout {
    var onInvalidate: (() -> Void)?

    override func invalidateLayout(with context: UICollectionViewLayoutInvalidationContext) {
        onInvalidate?()
        super.invalidateLayout(with: context)
    }
}

@MainActor private final class Screen {
    let view: UICollectionView
    var made = 0
    var invalidations = 0

    lazy var source: UICollectionViewDiffableDataSource<Int, Int> = {
        made += 1
        return UICollectionViewDiffableDataSource(collectionView: view) { view, path, _ in
            view.dequeueReusableCell(withReuseIdentifier: "cell", for: path)
        }
    }()

    init() {
        let layout = CheckingLayout { _, _ in
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(24))
            let item = NSCollectionLayoutItem(layoutSize: size)
            return NSCollectionLayoutSection(group: .vertical(layoutSize: size, subitems: [item]))
        }
        view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "cell")
        layout.onInvalidate = { [weak self] in
            guard let self else { return }
            self.invalidations += 1
            if self.invalidations == 1 { _ = self.source }
        }
    }
}

@main private struct DiffableFirstSnapshot {
    @MainActor static func main() {
        let screen = Screen()
        let source = screen.source
        precondition(screen.made == 1 && screen.view.dataSource === source)
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        snapshot.appendSections([0])
        snapshot.appendItems([1, 2])
        source.applySnapshotUsingReloadData(snapshot)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        screen.view.frame = CGRect(x: 0, y: 0, width: 310, height: 400)
        screen.view.layoutIfNeeded()
        precondition(screen.invalidations > 0 && screen.made == 1)
        precondition(screen.view.dataSource === source && screen.view.numberOfItems(inSection: 0) == 2)
        print("Diffable first snapshot passed")
    }
}
