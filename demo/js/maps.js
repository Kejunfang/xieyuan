// 地图以"格"为单位。tall 是物体立起来的高度（格），用来做斜俯视的纵深感。
const desk = (x, y) => ({ x, y, w: 1.4, h: 0.7, tall: 0.5, color: '#b98a5a' });

const MAPS = {
  classroom: {
    name: '教室',
    w: 14, h: 10,
    floor: ['#c9a876', '#c2a06e'],
    wall: '#e8e0cf',
    spawn: { x: 7, y: 8 },
    objects: [
      { x: 4, y: 0, w: 6, h: 0.4, tall: 1.4, color: '#2f5d47', label: '黑板', id: 'blackboard' },
      { x: 11.5, y: 0, w: 2, h: 0.4, tall: 1.2, color: '#d98c8c', label: '生日墙', id: 'birthday' },
      desk(2, 3), desk(5, 3), desk(8, 3), desk(11, 3),
      desk(2, 5.5), desk(5, 5.5), desk(8, 5.5), desk(11, 5.5),
      { x: 0, y: 7.5, w: 0.5, h: 1.8, tall: 1.2, color: '#7a5236', label: '门', id: 'door' },
    ],
    people: { xiaoman: { x: 9.5, y: 2 }, zhouye: { x: 3.5, y: 7 } },
  },
  mall: {
    name: '商场',
    w: 20, h: 11,
    floor: ['#d7d7e0', '#cbcbd6'],
    wall: '#8e86a8',
    spawn: { x: 10, y: 9 },
    objects: [
      { x: 1.5, y: 0, w: 4, h: 1.2, tall: 1.4, color: '#e0a458', label: '奶茶店', id: 'tea' },
      { x: 8, y: 0, w: 4, h: 1.2, tall: 1.4, color: '#5b8e7d', label: '书店', id: 'books' },
      { x: 14.5, y: 0, w: 4, h: 1.2, tall: 1.4, color: '#bc5f8a', label: '娃娃机', id: 'claw' },
      { x: 6, y: 5.5, w: 2.4, h: 0.7, tall: 0.5, color: '#8d6a4f', label: '长椅' },
      { x: 12, y: 5.5, w: 1.2, h: 1.2, tall: 1.1, color: '#4f8a55', label: '盆栽' },
      { x: 9, y: 10.4, w: 2, h: 0.5, tall: 0.4, color: '#7a5236', label: '出口', id: 'exit' },
    ],
    people: {},
  },
};
